#!/usr/bin/perl

################################################################################
#
# Cocktail ratings
#
# Called from the star links in _includes/edit_stars.html:
#   /cgi-bin/cocktail_rating.cgi?person=John&file=banana_daiquiri&rating=8
# where rating is 1-10 and is stored as 0.5-5 stars in _data/ratings/<file>.yaml
#
# 2025-01-18  Initial script
# 2026-12-02  Hardened:
#               - only the people in @PEOPLE can rate
#               - "file" must be a plain name that belongs to a real recipe
#                 (it used to go straight into a file path)
#               - "rating" must be a whole number 1-10
#               - everything printed back to the browser is HTML-escaped
#               - the ratings file is locked while it is rewritten
#               - link previewers / prefetchers no longer save ratings
#               - no longer needs /home/stmargarets/cgi-bin/common.pl
#
################################################################################
use strict;
use warnings;
use utf8;
use CGI::Lite;
use FindBin qw($Bin);
use Fcntl qw(:flock);

# New ratings files are group-writable (664), so the site owner can still edit and commit them
umask(0002);

# The only people allowed to rate (matched case-insensitively, saved as written here)
my @PEOPLE = qw(John Peter Owen);
my %PERSON = map { lc($_) => $_ } @PEOPLE;

# Live Linux server, otherwise the Mac (paths relative to this script's _cgi-bin/)
my ($DIR, $DIRincludes);
if (-d "/home/cocktails/src/mahnke-cocktails") {
    $DIR         = "/home/cocktails/src/mahnke-cocktails";
    $DIRincludes = "/home/cocktails/html";
} else {
    $DIR         = "$Bin/..";
    $DIRincludes = "$Bin/../_site";
}
my $DIRdata    = "$DIR/_data/ratings";
my $DIRrecipes = "$DIR/recipe";

#############################################################################
# Ignore bots, link previews and browser prefetching (a GET that changes data
# must not fire just because a link was pasted into a chat)
my $ua = $ENV{'HTTP_USER_AGENT'} // '';
if (   $ua =~ /bot|crawl|spider|slurp|facebookexternalhit/i
    || ($ENV{'HTTP_PURPOSE'} // '') =~ /prefetch|preview/i
    || ($ENV{'HTTP_X_MOZ'}   // '') =~ /prefetch/i ) {
    fail(403, "Not a browser request.", "bot/prefetch");
}

#############################################################################
# Parse and validate the request
unless ($ENV{'CONTENT_LENGTH'} || $ENV{'QUERY_STRING'}) {
    fail(400, "Missing rating details.", "empty request");
}

my $cgi = CGI::Lite->new;
my %F   = $cgi->parse_form_data;

my $person_in = param(\%F, 'person');
my $rating_in = param(\%F, 'rating');
my $file      = param(\%F, 'file');

my $person = $PERSON{ lc($person_in) }
    or fail(400, "Unknown person.", "person=" . clean($person_in));

$rating_in =~ s/^\s+|\s+$//g;
fail(400, "Rating must be a whole number from 1 to 10.", "rating=" . clean($rating_in))
    unless $rating_in =~ /^(?:10|[1-9])$/;

fail(400, "Invalid recipe name.", "file=" . clean($file))
    unless $file =~ /^[A-Za-z0-9_\-]{1,100}$/;
fail(404, "No such recipe.", "file=" . clean($file))
    unless known_recipe($file);

my $stars = $rating_in / 2;

&save_rating($person, $stars, $file, $rating_in);
exit;

#############################################################################
sub param {
    my ($f, $name) = @_;
    my $v = $f->{$name};
    return '' if !defined $v || ref $v;     # missing, or repeated (array) -> treat as empty
    return $v;
}

# A short, printable version of untrusted text, safe for the error log
sub clean {
    my ($s) = @_;
    $s = '' unless defined $s;
    $s =~ s/[^\x20-\x7e]/?/g;
    return substr($s, 0, 60);
}

sub esc {
    my ($s) = @_;
    $s = '' unless defined $s;
    $s =~ s/&/&amp;/g;
    $s =~ s/</&lt;/g;
    $s =~ s/>/&gt;/g;
    $s =~ s/"/&quot;/g;
    $s =~ s/'/&#39;/g;
    return $s;
}

sub fail {
    my ($code, $msg, $why) = @_;
    my %text = (400 => 'Bad Request', 403 => 'Forbidden', 404 => 'Not Found');
    print STDERR "cocktail_rating: rejected ($code) " . ($why // '') . "\n";
    print "Status: $code $text{$code}\nContent-type: text/plain; charset=utf-8\n\n$msg\n";
    exit;
}

# "file" is the recipe's iconfile name. It is allowed if it already has a ratings
# file, or matches a recipe file name, or is the iconfile of some recipe.
sub known_recipe {
    my ($name) = @_;
    return 1 if -e "$DIRdata/$name.yaml";
    return 1 if -e "$DIRrecipes/$name.md";

    opendir(my $dh, $DIRrecipes) or return 0;
    my @recipes = grep { /\.md$/ } readdir($dh);
    closedir($dh);

    foreach my $r (@recipes) {
        open(my $fh, '<:encoding(UTF-8)', "$DIRrecipes/$r") or next;
        while (my $line = <$fh>) {
            if ($line =~ /^iconfile:\s*["']?\Q$name\E["']?\s*$/) { close($fh); return 1; }
            last if $. > 30;                 # front matter is at the top of the file
        }
        close($fh);
    }
    return 0;
}

#############################################################################
sub save_rating {
    my ($person, $stars, $file, $rating_in) = @_;

    my $path  = "$DIRdata/$file.yaml";
    my $entry = "  - person: $person\n    rating: $stars\n";

    # '+>>' opens for reading and appending, and creates the file if it is new
    open(my $fh, '+>>:encoding(UTF-8)', $path) or fail(400, "Could not save rating.", "cannot open $path: $!");
    flock($fh, LOCK_EX) or fail(400, "Could not save rating.", "cannot lock $path: $!");
    seek($fh, 0, 0);
    my @lines = <$fh>;

    my ($out, $existed, $skip_old_rating) = ("", 0, 0);

    if (!@lines) {
        $out = "ratings:\n$entry";
        print STDERR "cocktail_rating: new file $path\n";
    } else {
        foreach my $line (@lines) {
            if ($skip_old_rating) {
                $skip_old_rating = 0;
                next if $line =~ /^\s+rating:/;          # the old rating of the entry being replaced
            }
            if ($line =~ /^\s*-\s*person:\s*(.+?)\s*$/ && lc($1) eq lc($person)) {
                $out .= $entry;                          # this person rated before: replace
                $skip_old_rating = 1;
                $existed = 1;
                next;
            }
            $out .= $line;
        }
        $out .= "\n" if $out ne '' && $out !~ /\n\z/;
        $out .= $entry unless $existed;
        print STDERR "cocktail_rating: " . ($existed ? "amended" : "added") . " $person in $path\n";
    }

    truncate($fh, 0);
    seek($fh, 0, 0);
    print $fh $out;
    close($fh);                                          # also releases the lock

    &print_output($out, $person, $rating_in, $stars, $file);
}

#############################################################################
sub getInclude {
    my ($in) = @_;
    return '' unless -e $in;
    open(my $fh, '<:encoding(UTF-8)', $in) or return '';
    local $/;
    my $text = <$fh>;
    close($fh);
    return $text // '';
}

#############################################################################
sub print_output {
    my ($saved, $person, $rating_in, $stars, $file) = @_;

    my $header = getInclude("$DIRincludes/header.incl");
    my $footer = getInclude("$DIRincludes/footer.incl");

    my ($e_person, $e_rating, $e_stars, $e_file, $e_saved) =
        map { esc($_) } ($person, $rating_in, $stars, $file, $saved);

    my $out = <<ENDOFHTML;
$header

<div class="grid-container two-thirds">
  <div>
    <h2>Thanks, $e_person!</h2>
    <p>Saved your rating of $e_rating out of 10 ($e_stars stars).</p>

    <h4>Wrote file: _data/ratings/$e_file.yaml</h4>
<pre>
$e_saved
</pre>
    <p><a href="/">Back to The Barspoon</a></p>
  </div>
  <div></div>
</div>

$footer
ENDOFHTML

    binmode STDOUT, ":utf8";
    print "Content-type: text/html; charset=utf-8\n\n$out\n";
    exit;
}
