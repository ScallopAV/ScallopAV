#!/usr/bin/perl
# Prints "PUBLISHED_EPOCH VERSION" for the daily virus definitions in ScallopAV's own
# definitions folder, or nothing.
# Usage: definitions.pl HOME
use strict;
use warnings;
use FindBin;
use lib $FindBin::Bin;
use ClamInstall;

my ($home) = @ARGV;
die "usage: $0 home\n" unless $home;
my $dir = ClamInstall::definitions_dir($home);
my @best;
for my $file ("$dir/daily.cld", "$dir/daily.cvd") {
    open(my $fh, '<:raw', $file) or next;
    read($fh, my $head, 512);
    close $fh;
    # ClamAV-VDB:date:version:signatures:level:md5:signature:builder:epoch
    my @field = split /:/, ($head // '');
    next unless @field >= 9 && $field[0] eq 'ClamAV-VDB' && $field[8] =~ /^(\d+)/;
    my $published = $1;
    @best = ($published, $field[2]) if !@best || $published > $best[0];
}
print "@best\n" if @best;
