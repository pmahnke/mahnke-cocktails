#!/usr/bin/perl
# The scaled amounts use singular and plural correctly: perl test/convert_units.t
# add_2x.pl runs the whole site build when loaded, so this pulls out just the unit table and the
# convert() code and tests those.
use strict;
use warnings;
use Test::More;
use FindBin qw($Bin);

open(my $fh, '<:utf8', "$Bin/../add_2x.pl") or die "Cannot read add_2x.pl: $!";
my $src = do { local $/; <$fh> };
close $fh;

my ($table) = $src =~ /(my %UNIT_FORMS;.*?)# --- end unit forms ---/s or BAIL_OUT('unit table not found in add_2x.pl');
my %code;
for my $name (qw(convert round_to_quarter)) {
    ($code{$name}) = $src =~ /^(sub \Q$name\E \{.*?^\})/ms or BAIL_OUT("sub $name not found in add_2x.pl");
}

my $program = "package Under; use strict; use warnings;\n"
    . "sub nearest { my (\$p, \$v) = \@_; return int(\$v / \$p + 0.5) * \$p; }\n"
    . "$table\n$code{round_to_quarter}\n$code{convert}\n1;\n";
eval $program or BAIL_OUT("could not load the code from add_2x.pl: $@");

sub four {                      # 1x, 1.5x, 2x, 3x as one string
    my ($meas, $min, $max) = @_;
    return join ' | ', map { Under::convert($meas, $_, $min, $max) } (1, 1.5, 2, 3);
}

is(four('bottle', 1),  '1 bottle | 1.5 bottles | 2 bottles | 3 bottles', 'bottle');
is(four('strips', 1),  '1 strip | 1.5 strips | 2 strips | 3 strips',     'written plural, one given: singular at 1x');
is(four('strips', 4),  '4 strips | 6 strips | 8 strips | 12 strips',     'strips');
is(four('pod', 0.5),   '0.5 pods | 0.75 pods | 1 pod | 1.5 pods',        'half a pod');
is(four('pods', 4),    '4 pods | 6 pods | 8 pods | 12 pods',             'pods');
is(four('coin', 1),    '1 coin | 1.5 coins | 2 coins | 3 coins',         'coin');
is(four('berries', 8), '8 berries | 12 berries | 16 berries | 24 berries', 'berries');
is(four('berry', 1),   '1 berry | 1.5 berries | 2 berries | 3 berries',  'berry');
is(four('slice', 1),   '1 slice | 1.5 slices | 2 slices | 3 slices',     'slice');
is(four('Slices', 2),  '2 slices | 3 slices | 4 slices | 6 slices',      'capital letter is tidied to lower case');
is(four('leaves', 4),  '4 leaves | 6 leaves | 8 leaves | 12 leaves',     'leaves');
is(four('leaf', 1),    '1 leaf | 1.5 leaves | 2 leaves | 3 leaves',      'leaf');
is(four('cup', 1),     '1 cup | 1.5 cups | 2 cups | 3 cups',             'cup');
is(four('pinch', 1),   '1 pinch | 1.5 pinches | 2 pinches | 3 pinches',  'pinch');
is(four('small scoop', 1), '1 small scoop | 1.5 small scoops | 2 small scoops | 3 small scoops', 'small scoop');
is(four('tea bags', 2), '2 tea bags | 3 tea bags | 4 tea bags | 6 tea bags', 'tea bags');
is(four('wedge', 1),   '1 wedge | 1.5 wedges | 2 wedges | 3 wedges',     'wedge');
is(four('part', 1),    '1 part | 1.5 parts | 2 parts | 3 parts',         'part');
is(four('drop', 1),    '1 drop | 1.5 drops | 2 drops | 3 drops',         'drop');
is(four('slices', 1, 2), '1 to 2 slices | 1.5 to 3 slices | 2 to 4 slices | 3 to 6 slices', 'a range is always plural');

# unchanged behaviour
is(four('dash', 1),    '1 dash | 1.5 dashes | 2 dashes | 3 dashes',      'dash (as before)');
is(four('barspoon', 1), '1 barspoon | 1.5 barspoons | 2 barspoons | 3 barspoons', 'barspoon (as before)');
is(four('whole', 1),   '1 whole | 1.5 whole | 2 whole | 3 whole',        'whole stays whole');
is(four('float', 1),   '1 float | 1.5 float | 2 float | 3 float',        'a unit not in the table is left alone');
is(four('Small', 1),   '1 Small | 1.5 Small | 2 Small | 3 Small',        '"1 Small" (a small peach) is left alone');
is(four('oz', 1),      '1 oz / 30 ml | 1.5 oz / 45 ml | 2 oz / 60 ml | 3 oz / 90 ml', 'oz and ml (as before)');
is(four('slice ', 1),  '1 slice | 1.5 slices | 2 slices | 3 slices',     'a trailing space in the recipe does not matter');

done_testing;
