#!/usr/bin/perl
# Quarantines or deletes files, after confirming that ClamAV still flags each one.
# Usage: threat_action.pl quarantine|delete QUARANTINEDIR CLAMSCAN DEFINITIONSDIR FILE...
use strict;
use warnings;
use FindBin;
use lib $FindBin::Bin;
use MailFiles;
use LibraryFiles;
use File::Basename qw(basename);
use File::Copy qw(move);
use File::Path qw(make_path);
use POSIX qw(strftime);

$| = 1;
my ($mode, $dir, $clam, $db, @files) = @ARGV;
die "usage: $0 quarantine|delete dir clamscan definitionsdir file...\n"
    unless @files && ($mode eq 'quarantine' || $mode eq 'delete');

my @present;
my $failed = 0;
for my $f (@files) {
    if (LibraryFiles::is_quarantine($f)) { print "REFUSED      already in quarantine: $f\n"; $failed++ }
    elsif (LibraryFiles::is_library($f)) { print "REFUSED      media library item, remove it in its own app: $f\n"; $failed++ }
    elsif (MailFiles::is_mail($f)) { print "REFUSED      mail file, remove the message in your mail app: $f\n"; $failed++ }
    elsif (!-l $f && -f $f) { push @present, $f }
    else { print "SKIPPED      not found or not a regular file: $f\n"; $failed++ }
}
exit 1 unless @present;

# Checking again guards against files that changed since the scan and against misread paths.
print "Checking ", scalar @present, " file(s) again before acting...\n";
open(my $scan, q{-|}, $clam, q{--stdout}, q{--no-summary}, "--database=$db", q{--}, @present) or die "cannot run $clam: $!\n";
my %found;
while (my $line = <$scan>) {
    $found{$1} = $2 if $line =~ /^(\/.*): (.+) FOUND$/;
}
close $scan;

if ($mode eq 'quarantine') {
    make_path($dir);
    chmod 0700, $dir or die "cannot secure $dir: $!\n";
}

my $stamp = strftime('%Y%m%d-%H%M%S', localtime);
my $n = 0;
for my $f (@present) {
    my $sig = $found{$f};
    if (!defined $sig) { print "SKIPPED      no longer detected, left in place: $f\n"; $failed++; next }
    if ($mode eq 'delete') {
        if (unlink $f) { print "DELETED      $f\n" }
        else { print "FAILED       $f ($!)\n"; $failed++ }
        next;
    }
    # The new name cannot collide, and the suffix stops the file being opened by double-click.
    my $dest;
    do { $dest = "$dir/$stamp-" . ++$n . '-' . substr(basename($f), -80) . '.quarantine' } while -e $dest;
    my $perm = sprintf '%o', (stat $f)[2] & 0777;
    if (move($f, $dest)) {
        chmod 0400, $dest;
        if (open(my $log, '>>', "$dir/manifest.tsv")) {
            print $log join("\t", $stamp, basename($dest), $sig, $f, $perm), "\n";
            close $log;
        }
        print "QUARANTINED  $f\n             -> $dest\n";
    } else { print "FAILED       $f ($!)\n"; $failed++ }
}
exit($failed ? 1 : 0);
