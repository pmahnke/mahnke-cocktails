#!/usr/bin/perl

################################################################################
#
# build_cocktails.pl - rebuild thebarspoon.com on the live server
#
# Run this BY HAND on the server (it is not a web script and refuses to run
# as one):
#
#   cd /home/cocktails/src/mahnke-cocktails
#   perl bin/build_cocktails.pl              # pull, add_2x.pl, search index, jekyll build, copy CGI scripts
#   perl bin/build_cocktails.pl --no-pull    # same, without "git pull"
#   perl bin/build_cocktails.pl --cgi-only   # only copy the CGI scripts
#
# Every step must succeed before the next one runs, so a broken add_2x.pl can no
# longer publish a half-processed site. The exit code is 0 only if everything worked.
#
# 2026-12-02  Rewritten: no web/token handling (it never ran as a git hook), lives in
#             bin/ instead of _cgi-bin/ so it is never copied to the live cgi-bin,
#             stops on the first failure, copies only the scripts listed below.
#
################################################################################
use strict;
use warnings;
use Fcntl qw(:flock);
use File::Copy qw(copy);

# Never run from the web server
if ($ENV{'GATEWAY_INTERFACE'} || $ENV{'REQUEST_METHOD'}) {
    print "Content-type: text/plain\n\nThis script is run from the command line only.\n";
    exit 1;
}

# Live server locations. The environment variables let you try it somewhere else.
my $GIT_REPO   = $ENV{'BARSPOON_REPO'} || '/home/cocktails/src/mahnke-cocktails';
my $PUBLIC_WWW = $ENV{'BARSPOON_WWW'}  || '/home/cocktails/html';
my $CGI_DEST   = $ENV{'BARSPOON_CGI'}  || '/home/cocktails/cgi-bin';

# The ONLY scripts that are copied from _cgi-bin/ to the live cgi-bin.
# Anything else in _cgi-bin/ stays in the repo and is never published.
my @CGI_FILES = qw(
    cocktail_search.cgi
    cocktail_rating.cgi
    new_recipe.cgi
);

my %opt = (pull => 1, site => 1);
foreach my $arg (@ARGV) {
    if    ($arg eq '--no-pull')  { $opt{pull} = 0 }
    elsif ($arg eq '--cgi-only') { $opt{pull} = 0; $opt{site} = 0 }
    elsif ($arg eq '--help' || $arg eq '-h') { usage(0) }
    else  { print "Unknown option: $arg\n"; usage(1) }
}

# Only one build at a time
open(my $lock, '>', "/tmp/build_cocktails.lock") or die "Cannot open lock file: $!\n";
flock($lock, LOCK_EX | LOCK_NB) or die "Another build is already running.\n";

chdir $GIT_REPO or die "Cannot go to $GIT_REPO: $!\n";
delete $ENV{'GIT_INDEX_FILE'};
delete $ENV{'GIT_DIR'};

my $start = time;

if ($opt{pull}) {
    step("Pulling the latest recipes and assets");
    run('git', 'pull', '--ff-only');
}

if ($opt{site}) {
    # The social/Pinterest PNGs are written straight into the live site folder (Jekyll is told
    # to leave them alone: keep_files in _config.yml), not into the repo for Jekyll to copy.
    $ENV{'BARSPOON_SOCIAL_DIR'}    = "$PUBLIC_WWW/assets/images/social";
    $ENV{'BARSPOON_PINTEREST_DIR'} = "$PUBLIC_WWW/assets/images/pinterest";

    step("Running add_2x.pl (recipes, SVGs, social images)");
    run($^X, 'add_2x.pl');

    step("Building the offline search index (search-index.json)");
    run($^X, 'bin/make_search_index.pl');

    step("Building the site with Jekyll into $PUBLIC_WWW");
    run('bundle', 'exec', 'jekyll', 'build', '--source', $GIT_REPO, '--destination', $PUBLIC_WWW);
}

step("Copying CGI scripts to $CGI_DEST");
my $problems = copy_cgi_files();

# Tell the user about anything else sitting in the live cgi-bin
if (opendir(my $dh, $CGI_DEST)) {
    my %managed = map { $_ => 1 } @CGI_FILES;
    my @others  = sort grep { !/^\./ && !$managed{$_} } readdir($dh);
    closedir($dh);
    if (@others) {
        print "\nNot managed by this script (still in $CGI_DEST, left untouched):\n";
        print "  $_\n" for @others;
    }
}

my $secs = time - $start;
if ($problems) {
    print "\nFinished with $problems problem(s) in ${secs}s.\n";
    exit 1;
}
print "\nDone in ${secs}s.\n";
exit 0;

################################################################################
sub step {
    my ($what) = @_;
    print "\n==> $what\n";
}

# Run a command (no shell), let its output show, and stop everything if it fails
sub run {
    my @cmd = @_;
    print "    \$ @cmd\n";
    my $rc = system(@cmd);
    if ($rc != 0) {
        my $why = $rc == -1 ? "could not start: $!" : "exit code " . ($rc >> 8);
        die "\nSTOPPED: '$cmd[0]' failed ($why). Nothing after this step was run.\n";
    }
}

# Copy each listed script to a temporary name first, then rename it into place,
# so a visitor can never run a half-copied script.
sub copy_cgi_files {
    my $problems = 0;
    foreach my $file (@CGI_FILES) {
        my $src = "$GIT_REPO/_cgi-bin/$file";
        my $dst = "$CGI_DEST/$file";
        my $tmp = "$CGI_DEST/.$file.new.$$";

        unless (-f $src) {
            warn "    MISSING  $src\n";
            $problems++;
            next;
        }
        unless (copy($src, $tmp)) {
            warn "    FAILED   $file ($!)\n";
            $problems++;
            next;
        }
        chmod 0755, $tmp;
        unless (rename($tmp, $dst)) {
            warn "    FAILED   $file ($!)\n";
            unlink $tmp;
            $problems++;
            next;
        }
        print "    copied   $file\n";
    }
    return $problems;
}

sub usage {
    my ($code) = @_;
    print "Usage: perl bin/build_cocktails.pl [--no-pull] [--cgi-only]\n";
    exit $code;
}
