#!/usr/bin/perl

# add_2x.pl
#
# Reads recipes in recipe/ (or specific filenames passed on the command line),
# converts and adds markup, extracts SVG layers & YAML component front matter,
# generates dynamic SVGs + social PNGs, and writes to recipe_processed/.
#
# Usage:
#   perl add_2x.pl                     # Process all recipes in recipe/
#   perl add_2x.pl negroni.md          # Process a single recipe
#   perl add_2x.pl recipe/negroni.md   # Also accepts a recipe/ path

use strict;
use warnings;
use Math::Round;
use utf8;
use open qw(:std :utf8);
use YAML::XS qw(LoadFile Load);
use Mojo::DOM;
use File::Spec;
use File::Basename qw(basename);
use File::Path ();
use Cwd qw(getcwd);

my $rootdir = getcwd();

my $dir   = $rootdir . "/recipe/";
my $mydir = $rootdir . "/recipe_processed/";

unless (-d $mydir) {
    mkdir $mydir or die "Cannot create directory $mydir: $!\n";
}

# ==============================================================================
# Dictionary Mappings (Match Phrase => Canonical SVG / Internal Slug)
# ==============================================================================
my %glassware = (
    'beer mug'             => 'pint',
    'glassware: cocktail'  => 'cocktail',
    'coupe'                => 'coupe',
    'collins'              => 'highball',
    'highball'             => 'highball',
    'high ball'            => 'highball',
    'martini'              => 'martini',
    'small low ball'       => 'low_ball',
    'low ball'             => 'rocks',
    'rocks glass'          => 'rocks',
    'footed rocks glass'   => 'footed_rocks_glass',
    'tiki mug'             => 'tiki',
    'hurricane'            => 'hurricane',
    'flared'               => 'nick_and_nora',
    'flute'                => 'flute',
    'cobbler'              => 'cobbler',
    'coffee mug'           => 'coffee',
    'copper mug'           => 'copper_mug',
    'glassware: mug'       => 'coffee',
    'cordial'              => 'cordial',
    'double old fashioned' => 'rocks',
    'gin balloon'          => 'gin_balloon',
    'goblet'               => 'goblet',
    'julep cup'            => 'julep_cup',
    'glassware: margarita' => 'margarita',
    'large glass'          => 'highball',
    'nick and nora'        => 'nick_and_nora',
    'nick & nora'          => 'nick_and_nora',
    'old fashioned'        => 'old_fashioned',
    'pint'                 => 'pint',
    'punch cups'           => 'coffee',
    'punch glass'          => 'punch_cup',
    'shot glass'           => 'shot',
    'sling'                => 'sling',
    'snifter'              => 'snifter',
    'tea cup'              => 'coffee',
    'tea cups'             => 'coffee',
    'tiki'                 => 'tiki',
    'sour'                 => 'sour',
    'whiskey glass'        => 'whiskey',
    'glassware: wine'      => 'wine',
);

my %garnishes = (
    'lime wedge'                => 'fruit_lime',
    'lime wheel'                => 'garnish-lime_wheel',
    'dehydrated lime wheel'     => 'garnish-dry_lime_wheel',
    'lime peel'                 => 'garnish-lime_peel',
    'lime oil'                  => 'garnish-lemon_peel_oil',
    'lime swath'                => 'garnish-lime_twist',
    'lime twist'                => 'garnish-lime_twist',
    'lime shell'                => 'half_lime_shell',

    'grapes'                    => 'fruit_grape',
    'grape'                     => 'fruit_grape',
    'green apple slice'         => 'slice_green_apple',
    'pineapple slice'           => 'slice_pineapple',
    'pear slice'                => 'fruit_pear',

    'lemon swath'               => 'twist_lemon',
    'lemon twist'               => 'twist_lemon',
    'clove studded lemon peel'  => 'garnish-lemon_peel_cloves',
    'lemon peel'                => 'garnish-lemon_peel',
    'lemon slice'               => 'garnish-lemon_slice',
    'lemon wedge'               => 'fruit_lemon',
    'dehydrated lemon wheel'    => 'garnish-dry_lemon_wheel',
    'lemon wheel'               => 'garnish-lemon_wheel',
    'lemon oil'                 => 'garnish-lemon_peel_oil',

    'clove studded orange peel' => 'garnish-orange_peel_cloves',
    'orange peel'               => 'garnish-orange_peel',
    'orange rind'               => 'garnish-orange_peel',
    'orange twist'              => 'twist_orange',
    'orange slice'              => 'garnish-orange_slice',
    'orange slices'             => 'garnish-orange_slice',
    'orange wheel'              => 'garnish-orange_wheel',
    'dehydrated orange wheel'   => 'garnish-dry_orange_wheel',
    'orange oil'                => 'garnish-orange_peel_oil',

    'grapefruit peel'           => 'garnish-grapefruit_peel',
    'grapefruit twist'          => 'twist_grapefruit',
    'grapefruit slice'          => 'garnish-grapefruit_slice',

    'umbrella'                  => 'garnish-umbrella',
    'cucumber'                  => 'garnish_cucumber',
    'cherry'                    => 'twist_cocktail-cherry',
    'maraschino cherry'         => 'twist_cocktail-cherry',
    'cherries on a toothpick'   => 'garnish-cherries_stick',
    'nutmeg'                    => 'spice_nutmeg',
    'grated coffee bean'        => 'spice_nutmeg',
    'grated cinnamon'           => 'spice_nutmeg',
    'grated chocolate'          => 'spice_nutmeg',
    'mint sprig'                => 'herb_mint',
    'mint'                      => 'herb_mint',
    'basil'                     => 'herb_basil',
    'thyme'                     => 'herb_thyme',
    'peach'                     => 'slice_peach',
    'sage'                      => 'herb_sage',
    'rosemary'                  => 'herb_rosemary',
    'blueberries'               => 'fruit_blueberries',
    'blackberries'              => 'fruit_blackberries',
    'peach slices'              => 'fruit_peach',
    'peach slice'               => 'fruit_peach',
    'raspberries'               => 'fruit_raspberries',
    'raspberry'                 => 'fruit_raspberries',
    'blackberry'                => 'fruit_blackberries',
    'strawberry'                => 'fruit_strawberry',
    'strawberries'              => 'fruit_strawberry',
    'olive'                     => 'fruit_olives',
    'pineapple wedge'           => 'slice_pineapple',
    'pineapple wedges'          => 'slice_pineapple',
    'pineapple fronds'          => 'garnish-pineapple_fronds',
    'pineapple frond'           => 'garnish-pineapple_fronds',
    'pineapple spear'           => 'slice_pineapple',
    'apple slice'               => 'slice_green_apple',
    'apple slices'              => 'slice_green_apple',
    'anise'                     => 'spice_anise',
    'cinnamon'                  => 'spice_cinnamon',
    'coffee beans'              => 'spice_coffee',
    'salted rim'                => 'garnish-salted_rim',
    'sugared rim'               => 'garnish-salted_rim',
    'sugar rim'                 => 'garnish-salted_rim',
    'drops of angostura'        => 'garnish-angostura_bitters',
    'straw'                     => 'straw',
    'paper plane'               => 'garnish-paper_plane',
);

my %tools = (
    'muddler'   => 'muddler',
    'bar spoon' => 'bar_spoon',
    'jigger'    => 'jigger',
    'squeezer'  => 'squeezer',
);

my %ice_types = (
    'crushed ice'    => 'ice_crushed',
    'cubed ice'      => 'ice_cubes',
    'ice cubes'      => 'ice_cubes',
    'large cube'     => 'ice_large',
    'large ice cube' => 'ice_large',
    'pebble ice'     => 'ice_pebble',
    'on the rocks'   => 'ice_cubes',
    'granita'        => 'ice_granita',
    'ice cone'       => 'ice_cone',
);

my %cocktail_types = (
    'shaken'          => 'shaken',
    'stirred'         => 'stirred',
    'method: blended' => 'blended',
);

# ==============================================================================
# Decoupled Mapping: SVG / Internal Slug => _data/components.yaml Badge Slug
#   - String value  -> maps to that exact _data/components.yaml key in YAML
#   - undef         -> SVG-only visual layer (omitted from YAML badge lists)
#   - Unlisted keys -> pass through unchanged
# ==============================================================================
my %svg_to_yaml_component = (
    # Glasses (master_*.svg templates -> _data/components.yaml keys)
    'cocktail'                  => 'martini',
    'low_ball'                  => 'rocks',
    'footed_rocks_glass'        => 'rocks',

    # Garnishes (master_*.svg layer IDs -> _data/components.yaml keys)
    'fruit_lime'                => 'slice_lime',
    'fruit_grape'               => 'garnish-grapes',
    'garnish-lemon_peel'        => 'twist_lemon',
    'garnish-orange_peel'       => 'twist_orange',
    'garnish-orange_wheel'      => 'garnish-orange_slice',
    'twist_grapefruit'          => 'garnish-grapefruit_peel',
    'garnish-grapefruit_slice'  => 'garnish-grapefruit_peel',
    'herb_rosemary'             => 'herb_thyme',
    'slice_peach'               => 'fruit_peach',
    'fruit_blueberries'         => 'fruit_blackberries',

    # SVG-only illustration layers (no standalone badge in _data/components.yaml)
    'bubbles'                   => undef,
    'ice_granita'               => undef,
    'half_lime_shell'           => undef,
    'garnish-salted_rim'        => undef,
    'garnish-angostura_bitters' => undef,
    'straw'                     => undef,
    'herb_basil'                => undef,
    'garnish-pineapple_fronds'  => undef,
    'garnish-paper_plane'       => undef,
);

my %master_svg_cache;

# External tools, looked up once
my $rsvg_bin = find_exe('rsvg-convert');
my $svgo_bin = find_exe('svgo');    # optional: shrinks the generated SVGs when installed
my @svgo_queue;                     # generated SVGs waiting for svgo
my $im_cmd   = find_exe('magick') ? 'magick' : 'convert';

# Icon slugs known to the site (_data/components.yaml)
my $components = {};
foreach my $cf ('_data/components.yml', '_data/components.yaml') {
    next unless -f "$rootdir/$cf";
    my $c = eval { LoadFile("$rootdir/$cf") };
    if (ref $c eq 'HASH') { $components = $c; last; }
    warn "Could not parse $cf: $@\n" if $@;
}
my %missing_components;

my %spirit;
my %spirit_title;   # slug => canonical display title from _spirit/*.md
read_spirit_data();

# --strict: exit with an error if any recipe has an ingredient problem (see the report at the end)
my $STRICT = grep { $_ eq '--strict' } @ARGV;
@ARGV = grep { $_ ne '--strict' } @ARGV;

# Problems found in the ingredient tables, reported at the end of the run
my @recipe_warnings;
my %KNOWN_UNIT = map { $_ => 1 } (
    'oz', 'ml', 'g', 'gram', 'grams', 'dash', 'dashes', 'whole', 'cup', 'cups',
    'barspoon', 'barspoons', 'leaf', 'leaves', 'pinch', 'swath', 'swaths',
    'teaspoon', 'teaspoons', 'tsp', 'tablespoon', 'tablespoons', 'tbsp', 'rinse',
    'slice', 'slices', 'drop', 'drops', 'stick', 'sticks', 'scoop', 'scoops',
    'part', 'parts', 'half', 'wedge', 'wedges', 'pound', 'cube', 'cubes',
    'splash', 'tea bags', 'sprig', 'sprigs',
    # counted things: the scaler just multiplies the number, so any of these are fine
    'strip', 'strips', 'pod', 'pods', 'bottle', 'bottles', 'coin', 'coins', 'spray', 'sprays',
    'berry', 'berries', 'float', 'small', 'medium', 'large', 'small scoop', 'large scoop',
    'cup', 'pinches', 'splashes', 'tea bag', 'pounds',
);

# --- unit forms ---
# Countable units: "1 slice" but "1 1/2 slices", "2 slices". Written either way in a recipe,
# the scaled amounts use the right one. (dash, barspoon, swath, teaspoon and tablespoon are
# handled in convert() itself.)
my %UNIT_FORMS;
foreach my $pair (
    ['cup', 'cups'], ['leaf', 'leaves'], ['slice', 'slices'], ['drop', 'drops'], ['stick', 'sticks'],
    ['scoop', 'scoops'], ['small scoop', 'small scoops'], ['large scoop', 'large scoops'],
    ['part', 'parts'], ['wedge', 'wedges'], ['cube', 'cubes'], ['sprig', 'sprigs'],
    ['strip', 'strips'], ['pod', 'pods'], ['bottle', 'bottles'], ['coin', 'coins'],
    ['spray', 'sprays'], ['berry', 'berries'], ['pinch', 'pinches'], ['splash', 'splashes'],
    ['tea bag', 'tea bags'], ['pound', 'pounds'], ['gram', 'grams'],
) {
    $UNIT_FORMS{$pair->[0]} = $pair;
    $UNIT_FORMS{$pair->[1]} = $pair;
}
# --- end unit forms ---

# Collect target files: either CLI-specified recipes or all recipes in recipe/
my @target_files;
if (@ARGV) {
    foreach my $arg (@ARGV) {
        my $base = basename($arg);
        $base .= '.md' unless $base =~ /\.md$/i;
        die "Recipe not found: $dir$base\n" unless -f "$dir$base";
        push @target_files, $base;
    }
} else {
    opendir(my $dir_fh, $dir) or die "Cannot open directory $dir: $!";
    @target_files = sort grep { /\.md$/ && $_ ne 'template.md' } readdir $dir_fh;
    closedir($dir_fh);
}

foreach my $file (@target_files) {
    my $infile = $dir . $file;
    open(my $in_fh, "<:utf8", $infile) or die "Cannot open $infile: $!\n";
    my @file_lines = <$in_fh>;
    close($in_fh);

    # ==========================================================================
    # Pass 1: Separate Front Matter and Body, extract variables
    # ==========================================================================
    my $in_front_matter = 0;
    my @front_matter_lines;
    my @body_lines;
    my $dash_count   = 0;
    my $recipe_title = "";
    my $rating       = 0;
    my $rating_count = 0;
    my $iconfile_val = "";
    my $page_image   = "";
    my $liquid_color = "#e6b741";
    my $fm_glass     = "";
    my $has_color    = 0;
    my $egg_white    = 0;
    my $wine_float   = 0;
    my $foam         = "";
    my $granita      = 0;
    my $is_syrup     = 0;

    foreach my $line (@file_lines) {
        if ($line =~ /^---\s*$/) {
            $dash_count++;
            if ($dash_count == 1) {
                $in_front_matter = 1;
                push @front_matter_lines, $line;
                next;
            } elsif ($dash_count == 2) {
                $in_front_matter = 0;
                push @front_matter_lines, $line;
                next;
            }
        }

        # Any line after the 2nd '---' is ALWAYS body, even if it has '---'
        if ($in_front_matter && $dash_count == 1) {
            if ($line =~ /^title:\s*(.*)/) {
                $recipe_title = $1;
                $recipe_title =~ s/^\s+|\s+$//g;
                $recipe_title =~ s/^["'](.*)["']$/$1/;
                $recipe_title =~ s/\\(['"])/$1/g;
            }

            if ($line =~ /^iconfile:\s*(.*)/) {
                $iconfile_val = $1;
                $iconfile_val =~ s/^\s+|\s+$//g;
                $iconfile_val =~ s/^["']|["']$//g;    # iconfile: "name" -> name (Jekyll strips the quotes too)
                ($rating, $rating_count) = process_ratings($iconfile_val);
            }

            if ($line =~ /^image:\s*(.*)/) {
                $page_image = $1;
                $page_image =~ s/['"]//g;
                $page_image =~ s/^\s+|\s+$//g;
            }

            if ($line =~ /^color:\s*(.*)/) {
                $liquid_color = $1;
                $liquid_color =~ s/['"]//g;
                $liquid_color =~ s/^\s+|\s+$//g;
                $has_color = 1;
            }

            if ($line =~ /^categories:.*\bsyrup\b/i) {
                $is_syrup = 1;
            }

            if ($line =~ /^glass:\s*(.*)/) {
                $fm_glass = $1;
                $fm_glass =~ s/['"]//g;
                $fm_glass =~ s/^\s+|\s+$//g;
            }

            push @front_matter_lines, $line;
        } else {
            push @body_lines, $line;
        }
    }

    my $slug = $file;
    $slug =~ s/\.md$//i;

    my $injected_image = 0;
    if ($has_color && !$page_image) {
        $page_image = "/assets/images/cocktail_${slug}_dynamic.svg";
        $injected_image = 1;
    }

    my $full_body_text = join("", @body_lines);

    my @garnish_lines;
    my $in_garnish_block = 0;
    foreach my $line (@body_lines) {
        if ($line =~ /garnish/i) {
            $in_garnish_block = 1;
            push @garnish_lines, $line;
        } elsif ($in_garnish_block && $line =~ /^\s+-/) {
            push @garnish_lines, $line;
        } else {
            $in_garnish_block = 0;
        }
    }
    my $garnish_text = join(" ", @garnish_lines);

    my @glass_lines;
    my $in_glass_block = 0;
    foreach my $line (@body_lines) {
        if ($line =~ /glassware/i) {
            $in_glass_block = 1;
            push @glass_lines, $line;
        } elsif ($in_glass_block && $line =~ /^\s+-/) {
            push @glass_lines, $line;
        } else {
            $in_glass_block = 0;
        }
    }
    my $glass_text = @glass_lines ? join(" ", @glass_lines) : $full_body_text;

    # Raw SVG/internal slugs (used in Pass 4 for master_*.svg & layer IDs)
    my @svg_glasses = find_matches($glass_text, \%glassware);
    if ($fm_glass) {
        @svg_glasses = ($fm_glass);
    }

    my @svg_garnishes = find_matches($garnish_text, \%garnishes);
    my $entire_file_text = join("", @file_lines);
    if ($entire_file_text =~ /champagne|prosecco|cava|sparkling wine|club soda|soda water|tonic|ginger ale|ginger beer|lager|beer/i) {
        push @svg_garnishes, 'bubbles';
    }
    if ($entire_file_text =~ /salted rim|sugared rim/i) {
        push @svg_garnishes, 'garnish-salted_rim';
    }
    if ($entire_file_text =~ /egg|heavy cream|whipped cream|aquafaba/i) {
        $egg_white = 1;
    }
    if ($entire_file_text =~ /float the red wine/i) {
        $wine_float = 1;
    }
    if ($entire_file_text =~ /foam:\s*["']?#([0-9a-fA-F]{3,6})["']?/i) {
        $foam = $1;
    }
    if ($entire_file_text =~ /granita/i) {
        $granita = 1;
    }
    my @svg_tools = find_matches($full_body_text, \%tools);
    my @svg_ice   = find_matches($full_body_text, \%ice_types);
    my @svg_types = find_matches($full_body_text, \%cocktail_types);

    # Translated YAML component slugs (mapped to _data/components.yaml keys)
    my @yaml_glasses   = to_component_slugs(\@svg_glasses);
    my @yaml_garnishes = to_component_slugs(\@svg_garnishes);
    my @yaml_tools     = to_component_slugs(\@svg_tools);
    my @yaml_ice       = to_component_slugs(\@svg_ice);
    my @yaml_types     = to_component_slugs(\@svg_types);

    check_components(\@yaml_glasses,   'glasses',   $file);
    check_components(\@yaml_garnishes, 'garnishes', $file);
    check_components(\@yaml_tools,     'tools',     $file);
    check_components(\@yaml_ice,       'ice',       $file);
    check_components(\@yaml_types,     'types',     $file);

    # ==========================================================================
    # Pass 2: Process Body Lines (Links, Scaling, Fractions, Schema)
    # ==========================================================================
    my $out           = "";
    my $FLAGnotes     = 0;
    my $pending_label = "";
    my @schema_ingredients;
    my @schema_steps;
    my $steps_done  = 0;     # the first Notes/Method section is the recipe's steps; later versions are not added
    my $notes_level = 2;     # heading depth of the Notes/Method heading being collected

    foreach my $line (@body_lines) {
        my ($minq, $maxq, $meas, $orig) = ("") x 4;

        $line =~ s/link recipe\//link recipe_processed\//;
        my $line_before_fix = $line;
        $line = normalize_amount_cell($line);
        if ($line ne $line_before_fix && $line_before_fix =~ /^\|([^\|]*)\|/) {
            my $was = $1;
            $line =~ /^\|([^\|]*)\|/;
            my $now = $1;
            $was =~ s/^\s+|\s+$//g; $now =~ s/^\s+|\s+$//g;
            push @recipe_warnings, "$file: amount '$was' was converted to '$now' (the page is fine, but please fix the recipe)";
        }

        if ($line =~ /^\|([^\|]*)\|([^\|]*)\|([^\|]*)/) {
            if ($1 !~ /(---|Amount)/) {
                my $raw_amount   = $1;
                my $raw_spirit   = $2;
                my $brand_spirit = $3;

                $raw_spirit   =~ s/\s+/ /g;
                $brand_spirit =~ s/\s+/ /g;
                $raw_spirit   =~ s/^\s+|\s+$//g;
                $brand_spirit =~ s/^\s+|\s+$//g;

                # Strip Markdown links for lookup while keeping display text intact
                my $plain_raw   = $raw_spirit;
                my $plain_brand = $brand_spirit;
                $plain_raw   =~ s/\[([^\]]+)\]\([^\)]+\)/$1/g;
                $plain_brand =~ s/\[([^\]]+)\]\([^\)]+\)/$1/g;

                check_ingredient_row($file, $raw_amount, $plain_raw);

                my $lc_raw   = lc($plain_raw);
                my $lc_brand = lc($plain_brand);

                if ($spirit{$lc_raw} && $raw_spirit !~ /\[/) {
                    my $slug_sp     = $spirit{$lc_raw};
                    my $spirit_link = qq|$raw_spirit [&#9432;](/spirit/$slug_sp/ "More $raw_spirit recipes")|;
                    $line =~ s/\Q$raw_spirit\E/$spirit_link/;
                }
                elsif ($spirit{$lc_brand} && $brand_spirit !~ /\[/) {
                    my $slug_sp     = $spirit{$lc_brand};
                    my $spirit_link = qq|$brand_spirit [&#9432;](/spirit/$slug_sp/ "More $brand_spirit recipes")|;
                    $line =~ s/\Q$brand_spirit\E/$spirit_link/;
                }

                if (!@schema_steps) {
                    my $s_raw_ingredient = "$raw_amount $plain_raw";
                    $s_raw_ingredient =~ s/\"/\'/g;
                    $s_raw_ingredient =~ s/<[^>]*>//g;
                    $s_raw_ingredient =~ s/\s+/ /g;
                    $s_raw_ingredient =~ s/^\s+|\s+$//g;
                    push @schema_ingredients, qq|  "$s_raw_ingredient"| if length $s_raw_ingredient;
                }
            }
        }

        my $step = $line;
        chomp($step);
        if ($FLAGnotes) {
            my $ends = ($line =~ /<\/div>/) ? 1 : 0;
            if ($line =~ /^\s*(\#+)\s/ && length($1) <= $notes_level) { $ends = 1; }   # the next version / section starts
            if ($ends) {
                $FLAGnotes  = 0;
                $steps_done = 1 if @schema_steps;
            }
        }

        if ($FLAGnotes && length($step) > 1 && $step !~ /^\s*$/ && $step !~ /^\s*\#+\s/) {
            $step =~ s/^\s*[-*]\s*//;
            $step =~ s/^\d+[.)]\s+//;      # "1. Blend until smooth" -> "Blend until smooth"
            $step =~ s/"/'/g;
            $step =~ s/<[^>]*>//g;
            $step =~ s/^\s+|\s+$//g;

            if ($step =~ /^[A-Za-z\s]+:$/) {
                $pending_label = $step;
            } else {
                if ($pending_label) {
                    $step = "$pending_label $step";
                    $pending_label = "";
                }
                push @schema_steps, qq|    {\n      "\@type": "HowToStep",\n      "text": "$step"\n    }|;
            }
        }

        if ($line =~ /^\s*(\#\#+)\s*(?:Notes|Method)\b/ && !@schema_steps && !$steps_done) {
            $FLAGnotes   = 1;
            $notes_level = length($1);
        }

        $line =~ s/^### /## /;

        if ($line =~ /\|\s+([0-9]*\.?[0-9]+) to ([0-9]*\.?[0-9]+) ([^\|]*)/) {
            $orig = "$1 to $2 $3";
            $minq = $1 * 1.0;
            $maxq = $2 * 1.0;
            $meas = $3;
        } elsif ($line =~ /\|\s+([0-9]*\.[0-9]+|[0-9]+) ([^\|]*)/) {
            $orig = "$1 $2";
            $minq = $1 * 1.0;
            $meas = $2;
        }

        if ($minq) {
            my $scale = convert($meas, 1, $minq, $maxq);
            my $ml    = qq|<span class="onex active">$scale</span> |;

            $scale = convert($meas, 1.5, $minq, $maxq);
            $ml   .= qq|<span class="onehalfx">$scale</span> |;

            $scale = convert($meas, 2, $minq, $maxq);
            $ml   .= qq|<span class="twox">$scale</span> |;

            $scale = convert($meas, 3, $minq, $maxq);
            $ml   .= qq|<span class="threex">$scale</span>|;

            $line =~ s/\Q$orig\E/$ml/;
        }

        if ($line !~ /stars:/) {
            $line =~ s/(0\.125|\.125)/ <sup>1<\/sup>&frasl;<sub>8<\/sub>/g;
            $line =~ s/(0\.1666*7|\.1666*7)/ <sup>1<\/sup>&frasl;<sub>6<\/sub>/g;
            $line =~ s/(0\.1875|\.1875)/ <sup>3<\/sup>&frasl;<sub>16<\/sub>/g;
            $line =~ s/(0\.25|\.25)/ <sup>1<\/sup>&frasl;<sub>4<\/sub>/g;
            $line =~ s/0\.3333*|\.3333*/ <sup>1<\/sup>&frasl;<sub>3<\/sub>/g;
            $line =~ s/(0\.375|\.375)/ <sup>3<\/sup>&frasl;<sub>8<\/sub>/g;
            $line =~ s/(0\.5|\.5)/ <sup>1<\/sup>&frasl;<sub>2<\/sub>/g;
            $line =~ s/0\.6666*7|\.6666*7/ <sup>2<\/sup>&frasl;<sub>3<\/sub>/g;
            $line =~ s/0\.8333*|\.8333*/ <sup>5<\/sup>&frasl;<sub>6<\/sub>/g;
            $line =~ s/(0\.75|\.75)/ <sup>3<\/sup>&frasl;<sub>4<\/sub>/g;
        }
        $out .= $line;
    }

    my $s_ingredient   = join(",\n", @schema_ingredients);
    my $s_instructions = join(",\n", @schema_steps);

    my $rating_json = "";
    if ($rating && $iconfile_val) {
        $rating_json = qq|  "aggregateRating": {
    "\@type": "AggregateRating",
    "ratingValue": "$rating",
    "bestRating": "5",
    "reviewCount": "$rating_count"
  },\n|;
    }

    my $schema_img = "";
    if ($page_image && $page_image =~ /\.svg$/i) {
        $schema_img = "{{ site.url }}/assets/images/social/${slug}_landscape.png";
    } elsif ($page_image) {
        my $raster_img = $page_image;
        $raster_img =~ s/.*\///;
        $schema_img = "{{ site.url }}/assets/images/$raster_img";
    } else {
        $schema_img = "{{ site.url }}/assets/images/category_{{ page.categories | first }}.png";
    }

    my $schema = qq~\n
<script type="application/ld+json">
{
  "\@context": "https://schema.org",
  "\@type": "Recipe",
  "author": {
    "\@type": "Person",
    "name": "{{ page.author }}"
  },
  "image": "$schema_img",
  "description": "{{ page.excerpt | markdownify | strip_html | normalize_whitespace | replace: '"', "'" }}",
  "recipeIngredient": [
$s_ingredient
  ],
  "name": "{{ page.title }}",
  "recipeInstructions": [
$s_instructions
  ],
  "recipeYield": "1 cocktail",
  "recipeCategory": "cocktail",
$rating_json  "recipeCuisine": "global",
  "prepTime": "PT2M",
  "cookTime": "PT15S",
  "keywords": "{{ page.title }}, cocktail, {{ page.eras }}, {% include category_metadata.html %}, {% include spirits_metadata.html %}"
}
</script>
~;

    # ==========================================================================
    # Pass 3: Rebuild Front Matter with Decoupled Component Keys & Stars
    # ==========================================================================
    my $final_front_matter = "---\n";

    if ($rating) {
        $final_front_matter .= "stars: $rating\n";
    }

    foreach my $line (@front_matter_lines) {
        next if ($line =~ /^---\s*$/);
        next if ($line =~ /^stars:/);
        next if ($line =~ /^glass:/);

        if ($line =~ /^foam:\s*(#.*)/) {
            my $hex_val = $1;
            $hex_val =~ s/\s+$//;
            $final_front_matter .= qq|foam: "$hex_val"\n|;
        } elsif ($line =~ /^color:\s*#+([0-9a-fA-F]{3,8})\s*$/) {
            $final_front_matter .= qq|color: "#$1"\n|;
        } elsif ($line =~ /^base_spirits:\s*(.*)/) {
            my $spirits_val = $1;
            $spirits_val =~ s/('|"|\[|\])//g;
            $spirits_val =~ s/^\s+|\s+$//g;
            my @items = split /\s*,\s*/, $spirits_val;

            my %seen_spirits;
            @items = map { canonical_spirit_title($_) } @items;
            @items = grep { length($_) && !$seen_spirits{$_}++ } @items;

            $final_front_matter .= "base_spirits: [" . join(", ", map { my $t = $_; $t =~ s/'/''/g; "'$t'" } @items) . "]\n";
        } else {
            $final_front_matter .= $line;
        }
    }

    if ($injected_image) {
        $final_front_matter .= "image: $page_image\n";
    }
    $final_front_matter .= "slug: $slug\n";
    $final_front_matter .= build_yaml_entry('glass',     \@yaml_glasses);
    $final_front_matter .= build_yaml_entry('garnishes', \@yaml_garnishes);
    $final_front_matter .= build_yaml_entry('tools',     \@yaml_tools);
    $final_front_matter .= build_yaml_entry('ice',       \@yaml_ice);
    $final_front_matter .= build_yaml_entry('type',      \@yaml_types);

    $final_front_matter .= "---\n";

    my $outfile = $mydir . $file;
    open(my $out_fh, ">:utf8", $outfile) or die "Cannot open newfile: $outfile: $!\n";
    print $out_fh $final_front_matter;
    print $out_fh $out;
    print $out_fh $schema;
    close($out_fh);

    # ==========================================================================
    # Pass 4: Generate Dynamic SVG Illustration (Using Canonical SVG Slugs)
    # ==========================================================================
    if ($page_image && $page_image =~ /\.svg$/i) {

        # Use the first glass named that has a master_*.svg; fall back to the first one named
        # (which gives the "No SVG template" warning below) so missing templates still show up.
        my ($template_glass) = grep { -e "$rootdir/assets/images/master_$_.svg" } @svg_glasses;
        $template_glass ||= $svg_glasses[0] || 'rocks';
        # Syrups and infusions (categories: [syrup]) are drawn as a bottle, unless the recipe sets
        # glass:, or it is a granita or a whipped cream, which do not belong in a bottle.
        $template_glass = 'syrup' if $is_syrup && !$fm_glass && !$granita && $slug !~ /whipped_cream/;
        # Whipped creams are drawn as a bowl of piped cream
        $template_glass = 'bowl' if $slug =~ /whipped_cream/ && !$fm_glass;
        my $template_file  = $rootdir . "/assets/images/master_" . $template_glass . ".svg";

        if (-e $template_file) {
            # The generated SVG is named after the recipe, so recipes that share a hand-drawn
            # image (category_julep.svg, cocktail_bloody_mary.svg) no longer overwrite each
            # other's drawing. A page that already points at a _dynamic.svg keeps that name.
            my $out_img = $page_image;
            $out_img =~ s/.*\///;
            $out_img = "cocktail_${slug}_dynamic.svg" unless $out_img =~ /_dynamic\.svg$/i;
            my $svg_out_path = $rootdir . "/assets/images/" . $out_img;

            # The social and Pinterest PNGs are build output, not site source. On the server,
            # bin/build_cocktails.pl points these at the live site folder so Jekyll never has to
            # copy 350 MB of them; elsewhere they go in assets/images/ (and Jekyll skips them).
            my $social_dir    = $ENV{'BARSPOON_SOCIAL_DIR'}    || $rootdir . "/assets/images/social";
            my $pinterest_dir = $ENV{'BARSPOON_PINTEREST_DIR'} || $rootdir . "/assets/images/pinterest";
            my $landscape_out = "$social_dir/${slug}_landscape.png";
            my $pinterest_out = "$pinterest_dir/${slug}_pin.png";

            my $svg_mtime      = -e $svg_out_path ? (stat($svg_out_path))[9] : 0;
            my $recipe_mtime   = (stat($infile))[9];
            my $template_mtime = (stat($template_file))[9];
            my $script_mtime   = (stat($0))[9];
            my $pngs_exist     = (-e $landscape_out && -e $pinterest_out) ? 1 : 0;

            if ($svg_mtime > $recipe_mtime && $svg_mtime > $template_mtime && $svg_mtime > $script_mtime && $pngs_exist) {
                print "Skipped SVG: $out_img (Up to date)\n";
            } else {
                if (!$master_svg_cache{$template_glass}) {
                    open(my $tmpl_fh, "<:utf8", $template_file) or warn "Cannot open $template_file: $!\n";
                    $master_svg_cache{$template_glass} = join("", <$tmpl_fh>);
                    close($tmpl_fh);
                }

                my $svg_content = $master_svg_cache{$template_glass};
                my $dom = Mojo::DOM->new($svg_content);

                # 2a. Inject Main Liquid Color
                if (my $liquid = $dom->at('#liquid-fill')) {
                    update_svg_style($liquid, "fill:$liquid_color;");
                }

                # 2b. Calculate and Inject Foam Color
                my $foam_color = lighten_color($liquid_color, 0.4);
                my $foam_extra = "opacity:0.80;fill-opacity:1;";
                if ($egg_white) {
                    $foam_color = "#fefaec";
                    $foam_extra = "opacity:0.95;fill-opacity:1;";
                }
                $foam_color = "#b0044e" if ($wine_float);
                $foam_color = "#$foam"   if ($foam);

                if (my $foam_el = $dom->at('#liquid-foam')) {
                    update_svg_style($foam_el, "fill:$foam_color;$foam_extra");
                }
                if (my $foam_el2 = $dom->at('#liquid-foam2')) {
                    update_svg_style($foam_el2, "fill:$foam_color;$foam_extra");
                }

                # 2c. Glass highlight color
                my $highlight_color = darken_color($liquid_color, 0.1);
                if (my $highlight = $dom->at('#liquid-highlight')) {
                    update_svg_style($highlight, "fill:$highlight_color;");
                }

                # 2d. Granita color
                for my $g_id ('#granita1', '#granita2', '#granita3') {
                    if (my $granita_el = $dom->at($g_id)) {
                        update_svg_style($granita_el, "fill:$foam_color;");
                    }
                }

                # 3. Toggle Garnishes and Ice using raw SVG layer IDs
                my %found_lookup;
                $found_lookup{$_} = 1 for @svg_garnishes;
                $found_lookup{$_} = 1 for @svg_ice;
                $found_lookup{'ice_crushed'} = 1 if $found_lookup{'ice_pebble'};   # pebble ice is drawn as crushed ice

                my %all_slugs;
                $all_slugs{$_} = 1 for values %garnishes;
                $all_slugs{$_} = 1 for values %ice_types;
                $all_slugs{'bubbles'} = 1;

                foreach my $slug_key (keys %all_slugs) {
                    if (my $el = $dom->at("#$slug_key")) {
                        if ($found_lookup{$slug_key}) {
                            $el->attr(display => 'inline');
                            if (my $style = $el->attr('style')) {
                                $style =~ s/(?:^|;)\s*display\s*:[^;]+//ig;
                                $style =~ s/^;+//;
                                $style =~ s/;+$//;
                                $style = $style ? "$style;display:inline;" : "display:inline;";
                                $el->attr(style => $style);
                            }
                        } else {
                            $el->remove;
                        }
                    }
                }

                $svg_content = $dom->to_string;

                open(my $svg_fh, ">:utf8", $svg_out_path) or warn "Cannot write $svg_out_path: $!\n";
                print $svg_fh $svg_content;
                close($svg_fh);

                # Queued for svgo, which runs once at the end of the run (see below)
                push @svgo_queue, $svg_out_path if $svgo_bin;

                print "Generated SVG: $svg_out_path\n";

                # -------------------------------------------------------------
                # Generate Raster Social PNGs (Excluded from Git)
                # -------------------------------------------------------------
                File::Path::make_path($social_dir)    unless -d $social_dir;
                File::Path::make_path($pinterest_dir) unless -d $pinterest_dir;

                my $display_title = $recipe_title;
                if (!$display_title) {
                    $display_title = $slug;
                    $display_title =~ s/[_-]/ /g;
                    $display_title =~ s/\b(\w)/\U$1/g;
                }

                my $caption_title = $display_title;
                $caption_title =~ s/%/%%/g;
                $caption_title =~ s/^@/\\@/;

                my $font_path = "$rootdir/assets/fonts/Raleway-Bold.ttf";
                unless (-e $font_path) {
                    $font_path = (-e "/Library/Fonts/Arial.ttf")
                        ? "/Library/Fonts/Arial.ttf"
                        : "/usr/share/fonts/truetype/msttcorefonts/Arial.ttf";
                }

                my $temp_raster   = "$rootdir/assets/images/_temp_${slug}.png";
                my $temp_text     = "$rootdir/assets/images/_temp_text_${slug}.png";
                my $temp_pin_text = "$rootdir/assets/images/_temp_pin_text_${slug}.png";

                my $rasterized = $rsvg_bin
                    ? run_cmd($rsvg_bin, '-d', 300, '-p', 300, $svg_out_path, '-o', $temp_raster)
                    : run_cmd($im_cmd, '-density', 300, $svg_out_path, $temp_raster);

                if ($rasterized && -e $temp_raster) {
                    my $land_ok =
                        run_cmd($im_cmd, '-size', '550x260', '-background', 'white', '-fill', '#231f20',
                                '-font', $font_path, '-pointsize', 50, '-gravity', 'west',
                                "caption:$caption_title", $temp_text)
                        && run_cmd($im_cmd, '-size', '1200x630', 'xc:white',
                                $temp_text, '-gravity', 'west', '-geometry', '+80+0', '-composite',
                                '(', $temp_raster, '-trim', '+repage', '-resize', 'x520', ')',
                                '-gravity', 'east', '-geometry', '+100+0', '-composite',
                                $landscape_out);

                    my $pin_ok =
                        run_cmd($im_cmd, '-size', '800x240', '-background', 'white', '-fill', '#231f20',
                                '-font', $font_path, '-pointsize', 80, '-gravity', 'center',
                                "caption:$caption_title", $temp_pin_text)
                        && run_cmd($im_cmd, '-size', '1000x1500', 'xc:white',
                                $temp_pin_text, '-gravity', 'north', '-geometry', '+0+80', '-composite',
                                '(', $temp_raster, '-trim', '+repage', '-resize', 'x950', ')',
                                '-gravity', 'center', '-geometry', '+0+60', '-composite',
                                $pinterest_out);

                    if ($land_ok && $pin_ok) {
                        print "Generated Social PNGs for $slug\n";
                    } else {
                        warn "Social PNGs for $slug were not fully generated\n";
                    }
                } else {
                    warn "Could not rasterize $svg_out_path - skipping social PNGs for $slug\n";
                }

                unlink $_ for grep { -e $_ } ($temp_text, $temp_pin_text, $temp_raster);
            }
        } else {
            warn "No SVG template for glass '$template_glass' ($template_file) - skipped images for $file\n";
        }
    }

    print "Processed & Saved: $outfile\n";
}

# Shrink the generated SVGs (30-55% smaller, they look the same). Safe here because the
# unused layers are already gone and nothing looks up ids in these files any more. svgo runs
# once for a whole batch of files and overwrites each in place: starting it once per file
# doubled the time a full rebuild took. Skipped when svgo is not installed.
if ($svgo_bin && @svgo_queue) {
    my $n = scalar @svgo_queue;
    while (my @batch = splice(@svgo_queue, 0, 100)) {
        run_cmd($svgo_bin, '--multipass', '--quiet', @batch)
            or warn "svgo could not optimise this batch of SVGs - they are left as generated\n";
    }
    print "Optimised $n SVG(s) with svgo\n";
}

# Remove processed copies whose recipe is gone (renamed or deleted), so search and the site
# stop showing them. recipe_processed/ is build output and not in git, so nothing else ever
# cleans it. Only on a full run: a run for a few recipes does not see the whole folder.
# index.md is the hand-made /recipe/ page that lives here, so it is always kept.
unless (@ARGV) {
    my %keep = map { $_ => 1 } 'index.md';
    opendir(my $pd, $mydir) or die "Cannot open directory $mydir: $!";
    my @stale = sort grep { /\.md$/ && !$keep{$_} && !-f "$dir$_" } readdir $pd;
    closedir($pd);
    foreach my $f (@stale) {
        if (unlink "$mydir$f") { print "Removed stale $mydir$f (no recipe/$f)\n" }
        else                   { warn "Could not remove stale $mydir$f: $!\n" }
    }
}

if (@recipe_warnings) {
    print "\n== Ingredient table check: " . scalar(@recipe_warnings) . " problem(s) ==\n";
    print "  $_\n" for @recipe_warnings;
    print "  (run with --strict to make these stop the build)\n" unless $STRICT;
}

if (%missing_components) {
    print "\n== Icon slugs not found in _data/components.yaml ==\n";
    foreach my $k (sort keys %missing_components) {
        print "  $k   (" . join(", ", sort keys %{ $missing_components{$k} }) . ")\n";
    }
}

exit 1 if ($STRICT && @recipe_warnings);

exit;

# ==============================================================================
# Helper: Translate SVG/Internal Slugs to _data/components.yaml Badge Slugs
# ==============================================================================
sub to_component_slugs {
    my ($raw_list_ref) = @_;
    my (@mapped, %seen);

    foreach my $slug (@$raw_list_ref) {
        my $yaml_slug = exists $svg_to_yaml_component{$slug}
            ? $svg_to_yaml_component{$slug}
            : $slug;
        next unless defined $yaml_slug && length $yaml_slug;
        push @mapped, $yaml_slug unless $seen{$yaml_slug}++;
    }
    return @mapped;
}

# ==============================================================================
# Helper: Robust SVG Style Attribute Updater
# ==============================================================================
sub update_svg_style {
    my ($element, $new_declarations) = @_;
    return unless $element;

    if ($new_declarations =~ /fill:\s*([^;]+)/i) {
        $element->attr(fill => $1);
    }

    my $style = $element->attr('style') || '';

    $style =~ s/(?:^|;)\s*fill\s*:[^;]+//ig;
    if ($new_declarations =~ /opacity:/i) {
        $style =~ s/(?:^|;)\s*opacity\s*:[^;]+//ig;
    }
    if ($new_declarations =~ /fill-opacity:/i) {
        $style =~ s/(?:^|;)\s*fill-opacity\s*:[^;]+//ig;
    }

    $style =~ s/^;+//;
    $style =~ s/;+$//;
    $new_declarations =~ s/^;+//;
    $new_declarations =~ s/;+$//;

    my $merged_style = $style ? "$style;$new_declarations;" : "$new_declarations;";
    $element->attr(style => $merged_style);
}

sub convert {
    my ($meas, $scale, $minq, $maxq) = @_;
    my $out    = "";
    my $FLAGoz = 0;
    my ($minml, $maxml);

    $minq = $minq * $scale;
    $maxq = $maxq * $scale if ($maxq);

    if ($meas =~ /oz/i) {
        # Scaled amounts (1.5x, 2x, 3x) snap to the nearest 1/4 oz, which is easier
        # to measure (3/8 oz becomes 1/2 oz) and keeps the oz and ml figures in
        # step. The 1x amount is shown exactly as written in the recipe.
        if ($scale != 1) {
            $minq = round_to_quarter($minq);
            $maxq = round_to_quarter($maxq) if ($maxq);
        }
        $FLAGoz = 1;
        $minml  = $minq * 30;
        $maxml  = $maxq * 30 if ($maxq);
    }

    if ($meas =~ /ml/i) {
        $FLAGoz = 1;
        $minml  = $minq;
        $maxml  = $maxq;
        $minq   = $minq / 30;
        $maxq   = $maxq / 30 if ($maxq);
        $meas   = "oz";
    }

    # "1 dash" but "1 1/2 dashes" / "2 dashes"
    my $is_one = (!$maxq && abs($minq - 1) < 0.0001) ? 1 : 0;
    if    ($meas =~ /dash/)       { $meas = $is_one ? "dash"       : "dashes"; }
    elsif ($meas =~ /barspoon/)   { $meas = $is_one ? "barspoon"   : "barspoons"; }
    elsif ($meas =~ /swath/)      { $meas = $is_one ? "swath"      : "swathes"; }
    elsif ($meas =~ /teaspoon/)   { $meas = $is_one ? "teaspoon"   : "teaspoons"; }
    elsif ($meas =~ /tablespoon/) { $meas = $is_one ? "tablespoon" : "tablespoons"; }
    else {
        (my $unit = lc $meas) =~ s/^\s+|\s+$//g;
        my $forms = $UNIT_FORMS{$unit};
        if ($forms) {
            my $want = $is_one ? $forms->[0] : $forms->[1];
            $meas = $want;                              # also tidies capitals and stray spaces: "Slices " -> "slices"
        }
    }

    $minml = nearest(1, $minml) if ($minml);
    $maxml = nearest(1, $maxml) if ($maxml);

    $out = $minq;
    $out .= " to " . $maxq if ($maxq);
    $out .= " $meas";

    if ($FLAGoz) {
        $out .= " / $minml";
        $out .= " to " . $maxml if ($maxml);
        $out .= " ml";
    }

    return $out;
}

# Tidy the Amount cell of an ingredient row so the scaler can read it:
#   3/4 oz, 1 1/2 oz  -> 0.75 oz, 1.5 oz      0.75oz -> 0.75 oz      1-2 dashes -> 1 to 2 dashes
# Checks one ingredient row (called for every table row that is not a header).
# The warnings only catch typos: the scaler multiplies the number whatever the unit is.
sub check_ingredient_row {
    my ($file, $amount, $ingredient) = @_;
    $amount     =~ s/^\s+|\s+$//g;
    $ingredient =~ s/^\s+|\s+$//g;
    $amount     =~ s/<[^>]*>//g;

    if ($amount eq '' && $ingredient eq '') { return; }     # a spare blank row
    if ($ingredient eq '') {
        # "1 egg white" with nothing in the Ingredient column is fine: the name is in the amount.
        # Only a bare number or a measure (1, 0.75 oz) with no name is a mistake.
        return if $amount =~ /^(?:\d*\.?\d+)(?: to \d*\.?\d+)? (?!(?:oz|ml|dash|dashes|barspoons?|tsp|tbsp|teaspoons?|tablespoons?|g|cups?)\b)\S+/i;
        push @recipe_warnings, "$file: amount '$amount' has no ingredient name";
        return;
    }
    if ($amount eq '') {
        push @recipe_warnings, "$file: '$ingredient' has no amount";
        return;
    }
    if ($amount =~ /^(\d*\.?\d+)(?: to (\d*\.?\d+))?(?: (.+))?$/) {
        my ($lo, $hi, $unit) = ($1, $2, $3);
        push @recipe_warnings, "$file: '$ingredient' has an amount of zero ('$amount')" if $lo == 0 && !defined $hi;
        push @recipe_warnings, "$file: '$ingredient' range '$amount' should go from low to high" if defined $hi && $lo >= $hi;
        if (defined $unit) {
            my $u = lc($unit);
            if ($u eq 'oz.') {
                push @recipe_warnings, "$file: '$ingredient' unit 'oz.' should be 'oz'";
            } elsif (!$KNOWN_UNIT{$u}) {
                push @recipe_warnings, "$file: '$ingredient' has an unknown unit '$unit' (amount '$amount')";
            }
        }
        return;
    }
    push @recipe_warnings, "$file: '$ingredient' amount '$amount' is not a number with a unit (examples: 0.75 oz, 2 dashes, 1 to 2 dashes)";
}

sub normalize_amount_cell {
    my ($line) = @_;
    return $line unless $line =~ /^\|([^\|]*)\|/;
    my $cell = $1;
    my $new  = $cell;

    if ($new =~ /^(\s*)(?:(\d+)\s+)?(\d+)\s*\/\s*(\d+)(?=\s|$)(.*)$/s) {
        my ($pad, $whole, $n, $d, $rest) = ($1, $2, $3, $4, $5);
        $new = $pad . fmt_decimal(($whole // 0) + $n / $d) . $rest if $d;
    }
    $new =~ s/^(\s*\d+(?:\.\d+)?)(?=[A-Za-z])/$1 /;
    $new =~ s/^(\s*)(\d+(?:\.\d+)?)\s*[-\x{2013}]\s*(\d+(?:\.\d+)?)(?=\s)/$1$2 to $3/;

    return $line if $new eq $cell;
    $line =~ s/^\|\Q$cell\E\|/|$new|/;
    return $line;
}

sub fmt_decimal {
    my ($v) = @_;
    my $s = sprintf("%.4f", $v);
    $s =~ s/0+$//;
    $s =~ s/\.$//;
    return $s;
}

sub round_to_quarter {
    my ($v) = @_;
    my $r = int($v / 0.25 + 0.5 + 1e-9) * 0.25;   # halves round up: 0.375 -> 0.5
    return $r > 0 ? $r : $v;                       # never round a real amount down to nothing
}

sub process_ratings {
    my ($stars, $count) = (0, 0);
    my $rating_file = $rootdir . "/_data/ratings/" . $_[0] . ".yaml";
    return (0, 0) if (!-e $rating_file);

    open(my $rating_fh, "<:utf8", $rating_file) || warn "Cannot open $rating_file: $!\n";
    while (<$rating_fh>) {
        if (/\brating:\s*["']?([0-9]*\.?[0-9]+)/) {
            $stars += $1;
            $count++;
        }
    }
    close($rating_fh);

    if ($count > 0) {
        my $avg = sprintf("%.1f", $stars / $count);
        $avg =~ s/\.0$//;
        return ($avg, $count);
    }
    return (0, 0);
}

sub find_matches {
    my ($text, $dictionary_ref) = @_;
    my %found_ids;

    my $clean_text = lc($text);
    $clean_text =~ s/[\r\n]+/ /g;
    $clean_text =~ s/[-*]/ /g;
    $clean_text =~ s/\s+/ /g;
    $clean_text =~ s/\([^)]+\)//g;

    my %dict = %{$dictionary_ref};
    my @sorted_terms = sort { length($b) <=> length($a) || $a cmp $b } keys %dict;

    # Longer terms are matched first so "small low ball" wins over "low ball". Each match is
    # blanked out with the same number of characters, so positions in the text stay put and
    # the results can be returned in the order they appear: for "Hurricane or large glass"
    # the hurricane comes first, and the first glass named is the one that gets drawn.
    foreach my $search_term (@sorted_terms) {
        my $id      = $dict{$search_term};
        my $lc_term = lc($search_term);

        my $pattern;
        if ($lc_term =~ /^(.*[^aeiou])y$/) {
            $pattern = quotemeta($1) . '(?:y|ies)';
        } else {
            $pattern = quotemeta($lc_term) . '(?:e?s)?';
        }

        while ($clean_text =~ /\b$pattern\b/g) {
            my ($start, $end) = ($-[0], $+[0]);
            $found_ids{$id} = $start if !exists $found_ids{$id} || $start < $found_ids{$id};
            substr($clean_text, $start, $end - $start) = '#' x ($end - $start);
            pos($clean_text) = $end;
        }
    }
    return sort { $found_ids{$a} <=> $found_ids{$b} || $a cmp $b } keys %found_ids;
}

sub build_yaml_entry {
    my ($key, $items_ref) = @_;
    my @items  = @$items_ref;
    my $result = "";

    return $result if !@items;

    my %seen;
    @items = grep { !$seen{$_}++ } sort @items;

    if (scalar(@items) == 1) {
        $result .= "$key: $items[0]\n";
    } else {
        $result .= "$key:\n";
        foreach my $item (@items) {
            $result .= "  - $item\n";
        }
    }
    return $result;
}

sub read_spirit_data {
    my $spirit_dir = '_spirit';
    opendir(my $dh, $spirit_dir) or die "Can't open directory $spirit_dir: $!";
    my @files = grep { /\.md$/ && -f "$spirit_dir/$_" } readdir($dh);
    closedir($dh);

    for my $file (@files) {
        my $filepath = "$spirit_dir/$file";
        open(my $fh, '<:encoding(UTF-8)', $filepath) or warn "Can't open $filepath: $!";

        my $front_matter = "";
        my $in_yaml      = 0;

        while (my $line = <$fh>) {
            $line =~ s/^\x{FEFF}//;
            if ($line =~ /^---\s*$/) {
                if ($in_yaml) { last; } else { $in_yaml = 1; next; }
            }
            $front_matter .= $line if $in_yaml;
        }
        close($fh);

        if ($front_matter) {
            my $yaml_data = eval { Load($front_matter) };

            if ($@ || ref $yaml_data ne 'HASH') {
                $yaml_data = {};
                while ($front_matter =~ /^([a-zA-Z0-9_-]+):\s*(["']?)(.*?)\2\s*$/gm) {
                    $yaml_data->{$1} = $3;
                }
            }

            my $slug = $yaml_data->{slug} // do {
                my $s = $file;
                $s =~ s/\.md$//;
                $s;
            };

            $slug = lc($slug);
            $slug =~ s/[àâä]/a/g;
            $slug =~ s/[éèêë]/e/g;
            $slug =~ s/[îï]/i/g;
            $slug =~ s/[ôö]/o/g;
            $slug =~ s/[ùûü]/u/g;
            $slug =~ s/ç/c/g;
            $slug =~ s/ñ/n/g;
            $slug =~ s/[^a-z0-9_\-]+/_/g;

            my $name = $yaml_data->{title} // $yaml_data->{name} // '';

            if ($name) {
                my $display_title = $name;
                $display_title =~ s/\s+/ /g;
                $display_title =~ s/^\s+|\s+$//g;
                $spirit_title{$slug} = $display_title if length $display_title;
                $name =~ s/['"]//g;
                $name =~ s/\s+/ /g;
                $name =~ s/^\s+|\s+$//g;
                $spirit{lc($name)} = $slug;
            }

            if ($yaml_data->{aliases}) {
                my $aliases = $yaml_data->{aliases};
                if (ref $aliases eq 'ARRAY') {
                    foreach my $alias (@$aliases) {
                        $alias =~ s/['"]//g;
                        $alias =~ s/\s+/ /g;
                        $alias =~ s/^\s+|\s+$//g;
                        $spirit{lc($alias)} = $slug;
                    }
                }
            }
        }
    }
}

sub normalize_hex {
    my ($hex) = @_;
    $hex =~ s/[#\s]//g;
    $hex =~ s/^([0-9a-fA-F])([0-9a-fA-F])([0-9a-fA-F])$/$1$1$2$2$3$3/;
    return $hex;
}

sub lighten_color {
    my ($hex, $percent) = @_;
    $hex = normalize_hex($hex);

    my $r = hex(substr($hex, 0, 2));
    my $g = hex(substr($hex, 2, 2));
    my $b = hex(substr($hex, 4, 2));

    $r = int($r + (255 - $r) * $percent);
    $g = int($g + (255 - $g) * $percent);
    $b = int($b + (255 - $b) * $percent);

    return sprintf("#%02x%02x%02x", $r, $g, $b);
}

sub darken_color {
    my ($hex, $percent) = @_;
    $hex = normalize_hex($hex);

    my $r = hex(substr($hex, 0, 2));
    my $g = hex(substr($hex, 2, 2));
    my $b = hex(substr($hex, 4, 2));

    $r = int($r - ($r * $percent));
    $g = int($g - ($g * $percent));
    $b = int($b - ($b * $percent));

    return sprintf("#%02x%02x%02x", $r, $g, $b);
}

sub canonical_spirit_title {
    my ($name) = @_;
    my $key = lc($name);
    $key =~ s/['"]//g;
    $key =~ s/\s+/ /g;
    $key =~ s/^\s+|\s+$//g;
    my $slug = $spirit{$key};
    return ($slug && $spirit_title{$slug}) ? $spirit_title{$slug} : $name;
}

sub find_exe {
    my ($name) = @_;
    foreach my $d (File::Spec->path()) {
        my $p = File::Spec->catfile($d, $name);
        return $p if -f $p && -x $p;
    }
    return '';
}

sub run_cmd {
    my @cmd = @_;
    my $rc = system(@cmd);
    if ($rc != 0) {
        warn "Command failed (exit " . ($rc >> 8) . "): $cmd[0]\n";
        return 0;
    }
    return 1;
}

sub check_components {
    my ($items, $section, $file) = @_;
    return unless ref $components->{$section} eq 'HASH';
    foreach my $slug (@$items) {
        next if exists $components->{$section}{$slug};
        $missing_components{"$section: $slug"}{$file} = 1;
    }
}