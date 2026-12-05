#!/usr/bin/perl
# Runs clamscan and condenses its output for the GUI.
# Usage: scan_helper.pl STATUSFILE FINDINGSFILE INCLUDEMEDIA(0|1) CLAMSCAN [args...] -- TARGET
use strict;
use warnings;
use FindBin;
use lib $FindBin::Bin;
use MailFiles;
use LibraryFiles;

my ($status_path, $findings_path, $include_media, @cmd) = @ARGV;
die "usage: $0 status findings includemedia clamscan [args] -- target\n" unless @cmd >= 3 && $cmd[-2] eq '--';
my $target = $cmd[-1];

my %s = (state => 'loading', scanned => 0, infected => 0, mail => 0, library => 0, libskipped => 0, skipped => 0, errors => 0, exit => '', current => '');
my ($in_summary, $saw_summary, $last_write) = (0, 0, 0);

open(my $report, '>', $findings_path) or die "cannot write $findings_path: $!";
{ my $old = select($report); $| = 1; select($old); }

sub write_status {
    open(my $fh, '>', "$status_path.tmp") or return;
    print $fh "$_=$s{$_}\n" for qw(state scanned infected mail library libskipped skipped errors exit current);
    close $fh;
    rename "$status_path.tmp", $status_path;
    $last_write = time;
}

# Infected paths, one per line, for the quarantine and delete buttons.
open(my $hits, '>', "$status_path.infected") or die "cannot write infected list: $!";
my %listed;
my (%limited, @mail_found, @library_found);

# The quarantine is never scanned. Library databases need the user's permission.
my $refusal = LibraryFiles::is_quarantine($target)
    ? "The ScallopAV quarantine folder is never scanned. Its files are already isolated."
    : !$include_media && LibraryFiles::is_database($target)
    ? "This is a Photos, iPhoto, Music, iTunes or TV library database.\nTo scan it, select Include media libraries and choose it again."
    : undef;
if ($refusal) {
    print $report "NOT SCANNED  $target\n\n$refusal\n";
    close $report;
    close $hits;
    @s{qw(state exit)} = ('refused', 0);
    write_status();
    exit 0;
}
splice @cmd, -2, 0, LibraryFiles::exclusions($include_media);
$s{libskipped} = (!$include_media && -d $target) ? 1 : 0;

write_status();

my $pid = open(my $scan, '-|');
die "fork failed: $!" unless defined $pid;
if (!$pid) {
    open(STDERR, '>&', \*STDOUT);
    { exec { $cmd[0] } @cmd; }
    print "ERROR: cannot run $cmd[0]: $!\n";
    exit 2;
}

my $stopped = 0;
$SIG{TERM} = $SIG{INT} = $SIG{HUP} = sub { $stopped = 1; kill 'TERM', $pid; };

while (defined(my $line = <$scan>)) {
    chomp $line;
    my $altered = ($line =~ s/[\x00-\x1f\x7f]/?/g);
    if ($line =~ /^-+ SCAN SUMMARY -+$/) {
        $in_summary = $saw_summary = 1;
        print $report "\n$line\n";
    } elsif ($in_summary) {
        print $report "$line\n";
    } elsif ($line =~ /^(\/.*): Heuristics\.Limits\.Exceeded\.?(\S*) FOUND$/) {
        # Not a threat: the file is over one of ClamAV's size or depth limits.
        my ($path, $limit) = ($1, $2);
        @s{qw(state current)} = ('scanning', $path);
        if (!$limited{$path}++) {
            $s{skipped}++;
            my $kind = MailFiles::is_mail($path) ? ' (mail file)' : '';
            print $report "NOT FULLY SCANNED$kind  over limit $limit\n          $path\n" if $s{skipped} <= 200;
            print $report "(further oversized files are counted but not listed)\n" if $s{skipped} == 201;
        }
    } elsif ($line =~ /^(\/.*): Virus\(es\) detected ERROR$/ && $limited{$1}) {
        # clamscan repeats each limit alert as an error.
    } elsif ($line =~ /^(\/.*): (?:OK|Empty file)$/) {
        @s{qw(state current)} = ('scanning', $1);
        $s{scanned}++;
    } elsif ($line =~ /^(\/.*): (.+) FOUND$/) {
        @s{qw(state current)} = ('scanning', $1);
        $s{scanned}++;
        $s{infected}++;
        my ($path, $signature) = ($1, $2);
        if (LibraryFiles::is_library($path)) {
            $s{library}++;
            print $report "INFECTED LIBRARY ITEM  $signature\n          $path\n";
            push @library_found, "$signature\n$path";
        } elsif (MailFiles::is_mail($path)) {
            $s{mail}++;
            my @details = MailFiles::message_details($path);
            print $report "INFECTED EMAIL  $signature\n          $path\n";
            print $report "          $_\n" for @details;
            push @mail_found, join("\n", "$signature", $path, @details);
        } else {
            print $report "INFECTED  $signature\n          $path\n";
            print $hits "$path\n" unless $altered || $listed{$path}++;
        }
    } elsif ($line =~ /ERROR|^(?:LibClamAV )?WARNING: .*(?:Can't|denied|not permitted)/i) {
        $s{errors}++;
        # Cap the noise: a full-disk scan can hit thousands of unreadable files.
        print $report "$line\n" if $s{errors} <= 200;
        print $report "(further errors are counted but not listed)\n" if $s{errors} == 201;
    } elsif ($line =~ /database is older than/) {
        print $report "WARNING: virus definitions are more than 7 days old. Run freshclam.\n";
    }
    write_status() if time != $last_write;
}

close $scan;
my $code = ($? & 127) ? 128 + ($? & 127) : $? >> 8;
$s{exit} = $code;
$s{state} = $stopped              ? 'stopped'
          : $s{infected}          ? 'infected'
          : $code == 0            ? 'clean'
          : ($s{skipped} && !$s{errors}) ? 'partial'
          : ($saw_summary && ($s{scanned} || $s{skipped})) ? 'incomplete'
          :                         'failed';
print $report "\nScan stopped by user.\n" if $stopped;
if ($s{skipped}) {
    print $report "\n$s{skipped} file(s) were too large or complex to scan fully. Do not assume they are clean.\n";
}
if ($s{libskipped}) {
    print $report "\nPhotos, iPhoto, Music, iTunes and TV library databases were not scanned.\nSelect Include media libraries to scan them.\n";
}
# Items that must be removed by hand: list them and say how, here and in a pop-up.
my $notice = '';
for ([\@mail_found, 'INFECTED EMAIL', MailFiles::advice()],
     [\@library_found, 'INFECTED MEDIA LIBRARY ITEM', LibraryFiles::advice()]) {
    my ($found, $title, $advice) = @$_;
    next unless @$found;
    print $report "\n----------- $title -----------\n$advice";
    my $more = @$found > 3 ? "\n\n...and " . (@$found - 3) . " more. See the results box." : '';
    my @shown = @$found > 3 ? @$found[0 .. 2] : @$found;
    $notice .= "$title\n\n" . join("\n\n", @shown) . "$more\n\n$advice\n";
}
if ($notice && open(my $fh, '>', "$status_path.notice")) {
    print $fh $notice;
    close $fh;
}
close $report;
close $hits;
write_status();
