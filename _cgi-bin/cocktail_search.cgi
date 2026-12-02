#!/usr/bin/perl

use strict;
use warnings;
use CGI::Lite;
use utf8::all;
use Encode qw(decode encode);
use YAML::XS qw(Load);
use FindBin qw($Bin);
use Unicode::Normalize;

my (%F, $site, $msg);
my ($DIR, $DIRincludes, $DIRposts, $common_path);

# 2. Check if we are on the Live Linux Server
if (-d "/home/cocktails/src/mahnke-cocktails") {
    $DIR         = "/home/cocktails/src/mahnke-cocktails";
    $DIRincludes = "/home/cocktails/html";
    $DIRposts    = "/home/cocktails/src/mahnke-cocktails/recipe_processed/";   # processed copies carry the real averaged stars
    $common_path = "/home/cocktails/cgi-bin/common.pl";
} 
# 3. Otherwise, we are on the Mac. Use $Bin to map paths dynamically!
else {
    # $Bin is /Users/.../_cgi-bin/
    $DIR         = "$Bin/..";
    $DIRincludes = "$Bin/../_site";
    $DIRposts    = "$Bin/../recipe_processed/";   # processed copies carry the real averaged stars
    $common_path = "$Bin/common.pl";
}

$site = "";


################################################################
my $cgi = new CGI::Lite;
%F = $cgi->parse_form_data;

if (($F{'a'} // '') eq "search" && defined $F{'q'} && length($F{'q'})) {
    $F{'q'} = decode("utf8", $F{'q'});
    
    # 1. Sanitize user input (Only letters, numbers, spaces, and hyphens)
    $F{'q'} =~ s/[^\p{L}\p{N}\s\-]//g;
    
    # Trim whitespace
    $F{'q'} =~ s/^\s+|\s+$//g;

    if (length($F{'q'}) > 0) {
        my $results_html = &performSearch($F{'q'});
        &printOutput($results_html);
    } else {
        &printOutput("<p>Invalid search query. Please try again.</p>");
    }
} else {
    &printOutput("Please enter a search term.");
}
exit;

###############################################
sub performSearch {
    my ($query) = @_;

    # Normalize the query to remove accents for matching
    my $normalized_query = NFD($query);
    $normalized_query =~ s/\pM//g;

    # Break normalized query into individual lowercase terms
    my @terms = split(/\s+/, lc($normalized_query));
    
    my %scored_files;

    opendir(my $dh, $DIRposts) or die "Cannot open directory $DIRposts: $!\n";
    my @files = grep { /\.md$/ && -f "$DIRposts/$_" && $_ !~ /template\.md/ } readdir($dh);
    closedir($dh);

    foreach my $file (@files) {
        my $filepath = "$DIRposts/$file";
        
        open(my $fh, '<:utf8', $filepath) or next;
        
        my $front_matter = "";
        my $body_text = "";
        my $in_yaml = 0;
        
        # Extract YAML vs Body Text
        while (my $line = <$fh>) {
            $line =~ s/^\x{FEFF}//; 
            if ($line =~ /^---\s*$/) {
                if ($in_yaml) { $in_yaml = 0; next; }
                else { $in_yaml = 1; next; }
            }
            if ($in_yaml) {
                $front_matter .= $line;
            } else {
                $body_text .= $line;
            }
        }
        close($fh);

        # The processed body has HTML (scaling spans, JSON-LD script): keep only the words
        $body_text =~ s{<script\b.*?</script>}{ }gis;
        $body_text =~ s/<[^>]*>/ /g;
        $body_text =~ s/&[a-z]+;|&#\d+;/ /gi;

        my $yaml = eval { Load(encode("utf8", $front_matter)) };
        next if $@ || ref $yaml ne 'HASH'; 

        # Extract searchable text fields (Leave original variables for display)
        my $title = $yaml->{title} // '';
        my $desc  = $yaml->{description} // $yaml->{excerpt} // '';
        my $permalink = $yaml->{permalink} // "/recipe/$file";
        $permalink =~ s/\.md$/\//; 

        my $spirits = "";
        my $raw_spirits = $yaml->{base_spirits} // $yaml->{categories} // '';
        
        if (ref $raw_spirits eq 'ARRAY') {
            $spirits = join(", ", @$raw_spirits);
        } else {
            $spirits = $raw_spirits;
        }
        
        my $score = 0;
        
        # Create accent-stripped, lowercase versions of the text for the matching engine
        my $search_title   = lc(NFD($title));       $search_title =~ s/\pM//g;
        my $search_spirits = lc(NFD($spirits));     $search_spirits =~ s/\pM//g;
        my $search_desc    = lc(NFD($desc));        $search_desc =~ s/\pM//g;
        my $search_body    = lc(NFD($body_text));   $search_body =~ s/\pM//g;
        
        # Evaluate each search term against this file's flattened contents
        foreach my $term (@terms) {
            my $term_score = 0;
            
            # TITLE (Highest Priority)
            if ($search_title =~ /\b\Q$term\E\b/) { $term_score += 20; }
            elsif ($search_title =~ /\Q$term\E/)  { $term_score += 10; } 
            
            # BASE SPIRIT (High Priority)
            if ($search_spirits =~ /\b\Q$term\E\b/) { $term_score += 15; }
            elsif ($search_spirits =~ /\Q$term\E/)  { $term_score += 7; }
            
            # DESCRIPTION (Medium Priority)
            if ($search_desc =~ /\b\Q$term\E\b/) { $term_score += 5; }
            
            # BODY TEXT (Low Priority)
            if ($search_body =~ /\b\Q$term\E\b/) { $term_score += 1; }
            
            $score += $term_score;
        }

        # If it matched anything, save it to our hash
        if ($score > 0) {
            $scored_files{$file} = {
                score     => $score,
                title     => $title,
                spirits   => $spirits,
                desc      => $desc,
                stars     => $yaml->{stars} // 0,
                permalink => $permalink
            };
        }
    }

    # Sort files numerically by score (Descending order)
    my @sorted_files = sort { $scored_files{$b}->{score} <=> $scored_files{$a}->{score} } keys %scored_files;

    return &prepareResults(\%scored_files, \@sorted_files, $query);
}

###############################################
sub prepareResults {
    my ($data_ref, $sorted_keys_ref, $query) = @_;
    my $result_html = "";

    if (scalar(@$sorted_keys_ref) == 0) {
        return qq |<table class="home_table" style="width: 100%;"><tr><th>Sorry, no results for '$query'</th></tr></table>|;
    }

    foreach my $file (@$sorted_keys_ref) {
        my $data = $data_ref->{$file};
        
        my $stars = $data->{stars};
        my $stars_text = $stars ? "$stars ★" : "";
        my $display_spirits = $data->{spirits};

        $result_html .= qq |
         <tr class="home_table">
           <th class="home_title"><a href="$site$data->{permalink}">$data->{title}</a></th>
           <td class="home_spirits">$display_spirits</td>
           <td class="home_stars">
               <div class="star-rating" style="--rating: $stars;" aria-label="Rating: $stars out of 5 stars">$stars_text</div>
           </td>
         </tr>
         <tr>
           <td colspan="3"><p class="text-sm text-gray-500">$data->{desc}</p></td>
         </tr>
        |;
    }
    
    return qq |<table class="home_table" style="width: 100%;"><tbody>$result_html</tbody></table>|;
}

###############################################
sub getInclude {

	my ($in) = "";

	return() if (!-e "$_[0]"); # file doesn't exist

	open (INCL, "$_[0]") || die "Can't open include $_[0]\n";
	while (<INCL>) {
		$in .= $_;
	}
	close (INCL);

	return($in);
}

###############################################
sub printOutput {
    my ($results) = @_;
    
    my $header = &getInclude($DIRincludes.'/header.incl');
    my $footer = &getInclude($DIRincludes.'/footer.incl');
    
    my $query_display = $F{'q'} // '';

    my $out = <<ENDOFHTML;
$header

<div class="grid-container two-thirds">
    <div>
      <h2>Search results for &ldquo;$query_display&rdquo;</h2>
      
      $results
    </div>
    <div></div><!-- empty 1/3 sidebar to keep layout balanced -->
</div>

$footer
ENDOFHTML

    binmode STDOUT, ":utf8";
    print "Content-type: text/html\n\n$out\n";
    exit;    
}