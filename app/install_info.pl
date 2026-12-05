#!/usr/bin/perl
# Tells the app which ClamAV to use, and prepares ScallopAV's definitions folder.
# Usage: install_info.pl HOME
# Prints key=value lines: found (kinds present, comma separated), kind, label, clamscan,
# freshclam, version, definitions, config and error. Empty values mean "none".
use strict;
use warnings;
use FindBin;
use lib $FindBin::Bin;
use ClamInstall;

my ($home) = @ARGV;
die "usage: $0 home\n" unless $home;

my @found = ClamInstall::found();
my $use = $found[0];
my %out = (
    found       => join(',', map { $_->{kind} } @found),
    kind        => $use ? $use->{kind} : '',
    label       => $use ? $use->{label} : '',
    clamscan    => $use ? $use->{clamscan} : '',
    freshclam   => $use && -x $use->{freshclam} ? $use->{freshclam} : '',
    version     => $use ? ClamInstall::version($use->{clamscan}) : '',
    definitions => ClamInstall::definitions_dir($home),
    config      => ClamInstall::config_file($home),
    error       => ClamInstall::prepare($home),
);
print "$_=$out{$_}\n" for qw(found kind label clamscan freshclam version definitions config error);
