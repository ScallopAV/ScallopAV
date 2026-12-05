#!/usr/bin/perl
# Creates ScallopAV's folders and describes any missing dependencies.
# Usage: setup_check.pl HOME
# Prints nothing when there is nothing to show. Otherwise the first line is
# READY or MISSING and the rest is the text for the results window.
use strict;
use warnings;
use FindBin;
use lib $FindBin::Bin;
use ClamInstall;
use File::Path qw(make_path);

my ($home) = @ARGV;
die "usage: $0 home\n" unless $home;

my $support = ClamInstall::support_dir($home);
my @folders = ("$home/Library/Logs/ScallopAV", $support, "$support/Quarantine", ClamInstall::definitions_dir($home));
my $marker = "$support/.welcomed";
my $first = !-e $marker;
my @problems;

for my $dir (@folders) {
    make_path($dir, { error => \my $errors }) unless -d $dir;
    push @problems, "Could not create the folder: $dir" unless -d $dir;
}
chmod 0700, "$support/Quarantine";
my $error = ClamInstall::prepare($home);
push @problems, $error if $error;

my @found = ClamInstall::found();
my $use = $found[0];
my $have_clam = defined $use;
my $have_fresh = $have_clam && -x $use->{freshclam};
my $have_db = ClamInstall::has_definitions($home);
my @steps;
if (!$have_clam) {
    push @steps, "Install ClamAV, the free antivirus engine ScallopAV uses. ScallopAV can do this for\n"
        . "   you: choose Install when it asks, or choose ScallopAV > Set Up ClamAV… in the menu bar.\n"
        . "   It shows each step as it happens. Apple's Installer may ask for an administrator password.\n\n"
        . "   To install ClamAV yourself instead, use Homebrew (brew install clamav) or the installer\n"
        . "   from https://www.clamav.net/downloads, then quit and reopen ScallopAV.";
} elsif (!$have_fresh) {
    push @steps, "The ClamAV updater (freshclam) is missing. Reinstall ClamAV ("
        . ($use->{kind} eq 'homebrew' ? "in Terminal, run: brew reinstall clamav" : "run the clamav.net installer again")
        . "), then quit and reopen ScallopAV.";
} elsif (!$have_db) {
    push @steps, "Download the virus definitions. ScallopAV does this automatically; you can also\n"
        . "   click FreshClam. It takes a minute or two (about 115 MB).";
}

# On Apple silicon with macOS 15 or later, ScallopAV recommends Homebrew's ClamAV.
my $want = ClamInstall::preferred();
my $has_official = grep { $_->{kind} eq 'official' } @found;
my ($recommend, $advice) = ('', '');
if ($have_clam && $want eq 'homebrew' && $use->{kind} eq 'official') {
    $recommend = 'RECOMMEND-SWITCH';
    $advice = "Recommended: switch to ClamAV from Homebrew\n\n"
        . "ScallopAV is using ClamAV from the clamav.net installer. It works, but on Apple silicon\n"
        . "ScallopAV recommends ClamAV from Homebrew: it is built for your Mac, Homebrew keeps it up\n"
        . "to date, and its installer does not need Rosetta.\n\n"
        . "To switch, choose ScallopAV > Set Up ClamAV… in the menu bar. It installs Homebrew and\n"
        . "ClamAV, then explains how to remove the copy from the clamav.net installer.\n";
} elsif ($have_clam && $want eq 'homebrew' && $has_official) {
    $recommend = 'RECOMMEND-REMOVE';
    $advice = "Recommended: remove the old copy of ClamAV\n\n"
        . "ScallopAV uses ClamAV from Homebrew, so the copy from the clamav.net installer is no longer\n"
        . "needed. Keeping both is harmless but wastes space and can be confusing.\n\n"
        . ClamInstall::removal_advice();
}

exit 0 unless $first || @steps || @problems || $advice;

print @steps || @problems ? "MISSING\n" : $recommend ? "$recommend\n" : "READY\n";
print "Thank you for using ScallopAV, a simple, free, open-source graphical user interface for ClamAV built with Apple Script.\n\n";
print "ScallopAV folders\n", map({ (-d $_ ? "  ready      " : "  MISSING    ") . "$_\n" } @folders), "\n";
print "Dependencies\n";
my $version = $have_clam ? ClamInstall::version($use->{clamscan}) : '';
my $engine = $have_clam ? "ClamAV scanner" . ($version ? " $version" : '') . ", from " . ClamInstall::source($use->{kind}) . " (clamscan)"
                        : 'ClamAV scanner (clamscan)';
for ([$engine, $have_clam], ['ClamAV updater (freshclam)', $have_fresh],
     ['Virus definitions (kept by ScallopAV)', $have_db]) {
    print $_->[1] ? "  installed  " : "  MISSING    ", $_->[0], "\n";
}
print "\n";
print map({ "$_\n\n" } @problems);
if ($advice && !@steps) {
    print $advice, "\n";
    print "Copy Results copies these instructions, including the commands.\n\n" if $recommend eq 'RECOMMEND-REMOVE';
}
if (@steps) {
    print "To finish setting up\n\n";
    my $n = 0;
    print map({ ++$n . ". $_\n\n" } @steps);
    print "Copy Results copies these instructions, including the commands.\n";
} elsif (!@problems && !$advice) {
    print "Everything is installed. Choose Scan My Mac, Scan Folder or Scan File to begin.\n";
    print "Use FreshClam to keep the virus definitions up to date.\n";
}
if ($first && open(my $fh, '>', $marker)) { close $fh }
