#!/usr/bin/perl
###############################################################
#  cocktail_search.cgi - The Barspoon recipe search
#   The searching, scoring and page building are done by common_search.pl
#   (shared with transitionelement.com and mahnke.net, kept in
#   transitionelement-cgi-bin). This script only says where the recipes
#   are and how a result row looks.
#
#   Scoring: title 20 / base spirit and category 15 / description and
#   excerpt 5 / recipe text 1-4. Every word must match. Equal scores are
#   ordered by star rating, then name.
###############################################################
use strict;
use warnings;
use CGI::Lite;
use FindBin qw($Bin);

my ($DIRposts, $DIRincludes, $shared);
if (-d "/home/cocktails/src/mahnke-cocktails") {
    # live server
    $DIRposts    = "/home/cocktails/src/mahnke-cocktails/recipe_processed/";   # processed copies carry the real averaged stars
    $DIRincludes = "/home/cocktails/html";
    $shared      = "/home/transitionelement/cgi-bin";
} else {
    # the Mac: paths relative to this script
    $DIRposts    = "$Bin/../recipe_processed/";
    $DIRincludes = "$Bin/../_site";
    $shared      = "$Bin/../../transitionelement-cgi-bin";
}
require "$shared/common_search.pl";

my %F;
%F = CGI::Lite->new->parse_form_data if $ENV{'CONTENT_LENGTH'} || $ENV{'QUERY_STRING'};

# the link: the recipe's permalink, or /recipe/<file name>/
sub recipe_url {
    my ($meta, $path) = @_;
    my $pl = _meta_str($meta->{permalink});
    return ($pl, 0) if length $pl;
    my ($name) = $path =~ m{([^/]+?)\.[^./]+$};
    return ("/recipe/$name/", 0);
}

sub as_list {
    my ($v) = @_;
    return ref $v eq 'ARRAY' ? @$v : (defined $v && length $v ? ($v) : ());
}

sub stars_of {
    my ($r) = @_;
    my $s = _meta_str($r->{meta}{stars});
    return $s =~ /^\d(?:\.\d+)?$/ ? $s + 0 : 0;
}

# one recipe = two table rows: name / spirits / stars, then a line of text
sub recipe_row {
    my ($r, $q, $snip, $title, $href) = @_;
    my $m = $r->{meta};

    my @spirits = as_list($m->{base_spirits});
    @spirits = as_list($m->{categories}) unless @spirits;
    my $spirits_html = search_highlight(join(', ', @spirits), $q);

    my $stars = stars_of($r);
    my $stars_text = $stars ? "$stars &#9733;" : '';

    # a short description; if the words matched elsewhere, show where
    my $desc = _clean_text(_meta_str($m->{description}));
    if (!length $desc) {
        $desc = _clean_text(_meta_str($m->{excerpt}));
        $desc = substr($desc, 0, 220) . "\x{2026}" if length($desc) > 220;
    }
    my $line = search_highlight($desc, $q);
    $line .= qq(<br><span class="search-match">$snip</span>) if $line !~ /<mark>/ && length $snip;

    return qq(
         <tr class="home_table">
           <th class="home_title"><a href="$href">$title</a></th>
           <td class="home_spirits">$spirits_html</td>
           <td class="home_stars">
               <div class="star-rating" style="--rating: $stars;" aria-label="Rating: $stars out of 5 stars">$stars_text</div>
           </td>
         </tr>
         <tr>
           <td colspan="3"><p class="text-sm text-gray-500">$line</p></td>
         </tr>
    );
}

my $page = search_handle(
    form        => \%F,
    dir         => $DIRposts,
    include_dir => $DIRincludes,
    site_name   => 'The Barspoon',
    action      => '/cgi-bin/cocktail_search.cgi',
    show_form   => 0,                              # the site header already has a search box
    page_size   => 25,
    exclude     => qr/template\.md\z/,
    url_fn      => \&recipe_url,
    sort_fn     => sub { $_[1]{score} <=> $_[0]{score} || stars_of($_[1]) <=> stars_of($_[0]) || $_[0]{title} cmp $_[1]{title} },
    render      => \&recipe_row,
    list_open   => qq(<table class="home_table" style="width: 100%;"><tbody>\n),
    list_close  => qq(</tbody></table>\n),
    wrap_open   => qq(<div class="grid-container two-thirds">\n<div>\n),
    wrap_close  => qq(\n</div>\n<div></div><!-- empty 1/3 sidebar to keep layout balanced -->\n</div>),
);

binmode STDOUT, ':encoding(UTF-8)';
print "Content-type: text/html; charset=utf-8\n\n$page";
