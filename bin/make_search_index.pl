#!/usr/bin/perl
################################################################################
#
# make_search_index.pl - build search-index.json for the offline search
#
#   perl bin/make_search_index.pl                  # recipe_processed/ -> search-index.json
#   perl bin/make_search_index.pl --posts DIR --out FILE
#
# Run it after add_2x.pl (which writes recipe_processed/ with the real averaged
# star ratings) and before "jekyll build" - build_cocktails.pl does this for you.
# Jekyll then copies search-index.json to the site, the service worker saves it on
# the phone, and /offline-search/ searches it when there is no signal.
#
# It uses the same reading code as the live search (common_search.pl, shared with
# transitionelement.com and mahnke.net), so a recipe is cleaned the same way.
# Per recipe it stores:  u url  t title  s stars  d description  x excerpt
#                        g categories and base spirits  b ingredients, brands and notes
# The four scaled amounts (1x, 1.5x, 2x, 3x) are cut down to nothing: only
# the ingredient and brand columns are searchable, as people search by name.
#
################################################################################
use strict;
use warnings;
use utf8;
use File::Find ();
use File::Basename qw(dirname);
use FindBin qw($Bin);
use JSON::PP ();

binmode STDOUT, ':encoding(UTF-8)';

my ($posts, $out, $shared);
while (@ARGV) {
    my $a = shift @ARGV;
    if    ($a eq '--posts')  { $posts  = shift @ARGV }
    elsif ($a eq '--out')    { $out    = shift @ARGV }
    elsif ($a eq '--shared') { $shared = shift @ARGV }
    else { die "Unknown option: $a\nUsage: make_search_index.pl [--posts DIR] [--out FILE] [--shared DIR]\n" }
}
$posts ||= "$Bin/../recipe_processed";
$out   ||= "$Bin/../search-index.json";
($shared) = grep { defined && -f "$_/common_search.pl" }
    ($shared, "/home/transitionelement/cgi-bin", "$Bin/../../transitionelement-cgi-bin")
    unless defined $shared && -f "$shared/common_search.pl";
die "Cannot find common_search.pl (try --shared DIR)\n" unless $shared;
die "No recipe folder at $posts\n" unless -d $posts;
require "$shared/common_search.pl";

my $index = build_index($posts);
die "No recipes found in $posts - not writing an empty index.\n" unless @$index;

my $json = JSON::PP->new->utf8->canonical->encode($index);
my $tmp  = "$out.new.$$";
open(my $fh, '>', $tmp) or die "Cannot write $tmp: $!\n";
binmode $fh;
print $fh $json;
close $fh or die "Cannot close $tmp: $!\n";
rename $tmp, $out or die "Cannot rename $tmp to $out: $!\n";
printf "    search index: %d recipes, %.0f KB -> %s\n", scalar(@$index), length($json) / 1024, $out;
exit 0;

################################################################################

sub build_index {
    my ($dir) = @_;
    my @files;
    File::Find::find({ no_chdir => 1, wanted => sub {
        push @files, $File::Find::name if /\.(?:md|markdown)\z/i && -f $_ && !/template\.md\z/;
    } }, $dir);

    my @rows;
    for my $path (sort @files) {
        my $raw = main::_slurp($path);
        next unless defined $raw;
        my ($meta, $body) = main::_parse_post($raw, $path);
        my $title = main::_clean_text(main::_meta_str($meta->{title}));
        next unless length $title;

        my $url = main::_meta_str($meta->{permalink});
        unless (length $url) {
            my ($name) = $path =~ m{([^/]+?)\.[^./]+$};
            $url = "/recipe/$name/";
        }
        my $stars = main::_meta_str($meta->{stars});
        $stars = $stars =~ /^\d(?:\.\d+)?$/ ? $stars + 0 : 0;

        push @rows, {
            u => $url,
            t => $title,
            s => $stars,
            d => main::_clean_text(main::_meta_str($meta->{description})),
            x => main::_clean_text(main::_meta_str($meta->{excerpt})),
            g => main::_clean_text(join ' ', map { main::_meta_str($meta->{$_}) } qw(tags category categories base_spirits keywords)),
            b => recipe_text($body),
        };
    }
    return \@rows;
}

# The ingredients and brands, then the notes. No amounts, no JSON-LD, no Liquid.
sub recipe_text {
    my ($body) = @_;
    $body = '' unless defined $body;
    $body =~ s{<span\b[^>]*class="[^"]*\b(?:onehalfx|twox|threex)\b[^"]*"[^>]*>.*?</span>}{ }gs;
    my @keep;
    for my $line (split /\r?\n/, $body) {
        if ($line =~ /^\s*\|/) {
            next if $line =~ /^\s*\|[\s:|-]+\|?\s*$/;                  # | --- | --- |
            my @c = split /\|/, $line, -1;
            shift @c;                                                   # the text before the first |
            my $amount = shift @c;
            pop @c if @c && $c[-1] =~ /^\s*$/;
            my $names = join ' ', @c;
            $names = $amount if $names !~ /\S/ && defined $amount;      # "| 1 egg white | | |": the name is in the amount
            next if $names =~ /^\s*Ingredient\s+Brand\s*$/i;
            push @keep, $names;
        } else {
            push @keep, $line;
        }
    }
    my $t = main::_clean_text(join "\n", @keep);
    $t =~ s/\x{24D8}//g;                                                # the little (i) link marks
    $t =~ s/\s+/ /g;
    $t =~ s/^ | $//g;
    return $t;
}
