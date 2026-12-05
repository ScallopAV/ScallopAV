#!/usr/bin/perl
# Finder stores details of the build machine in .DS_Store: the temporary build path (also as
# cut-off leftovers in unused space) and the IDs of the disks it was built on. Overwrite them
# with the same number of characters, so the file stays valid.
# Usage: scrub_dsstore.pl .DS_Store WORKDIR
use strict;
use warnings;
use Encode qw(encode);
use File::Basename qw(dirname);
my ($file, $work) = @ARGV;
open(my $in, '<:raw', $file) or die "$file: $!\n";
my $data = do { local $/; <$in> };
close $in;

sub blank {
    my ($text, $fill) = @_;
    for my $enc ('UTF-8', 'UTF-16BE', 'UTF-16LE') {
        my $old = encode($enc, $text);
        (my $plain = $text) =~ s/[^-]/$fill/g;
        my $new = encode($enc, $plain);
        $data =~ s/\Q$old\E/$new/g;
    }
}

# Parts of the build path, whole and cut short at either end (at least 6 characters).
my %system = map { $_ => 1 } qw(private tmp var folders Users T);
for my $part (grep { length > 1 && !$system{$_} } split m{/}, $work) {
    blank($part, 'x');
    for (my $n = length($part) - 1; $n >= 6; $n--) {
        blank(substr($part, 0, $n), 'x');
        blank(substr($part, -$n), 'x');
    }
}

# IDs of this Mac's disks and of the Mac itself; keep the DMG's own volume ID.
my $own = '';
my $info = `/usr/sbin/diskutil info "@{[dirname($file)]}" 2>/dev/null`;
$own = uc $1 if $info =~ /Volume UUID:\s+(\S+)/;
my %ids;
$ids{uc $1}++ while `/usr/sbin/diskutil info -all 2>/dev/null` =~ /UUID:\s+([0-9A-Fa-f-]{36})/g;
$ids{uc $1}++ while `/usr/sbin/diskutil apfs list 2>/dev/null` =~ /\b([0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12})\b/g;
$ids{uc $1}++ if `/usr/sbin/ioreg -rd1 -c IOPlatformExpertDevice` =~ /"IOPlatformUUID" = "([^"]+)"/;
for my $id (grep { $_ ne $own } keys %ids) {
    blank($_, '0') for $id, lc $id;
}

open(my $out, '>:raw', $file) or die "$file: $!\n";
print $out $data;
close $out or die "$file: $!\n";
