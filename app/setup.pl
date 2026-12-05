#!/usr/bin/perl
# Installs everything ScallopAV needs, showing a live checklist.
# Usage: setup.pl REPORTFILE HOME
# REPORTFILE is rewritten about once a second: checklist first, then the detailed output.
# Exit status 0 means ScallopAV is ready to scan.
#
# How ClamAV is installed when it is missing:
#   Apple silicon, macOS 15 or later -> brew install clamav, installing Homebrew first
#                                       with its official installer package if needed
#   Intel, or older macOS            -> the clamav.net installer package
# Homebrew publishes ready-made ClamAV only for Apple silicon with macOS 15 or later
# (checked 2026-12-04). Elsewhere brew would compile it from source, which is slow and
# fragile, and Homebrew is ending Intel support. The clamav.net package is universal;
# only its installer needs Rosetta on Apple silicon, which is why it is not used there.
# Packages are downloaded from the projects' GitHub releases over HTTPS and opened in
# Apple's Installer only if signed by the expected developer and notarised by Apple.
# The administrator password is asked for by Apple's Installer, never by ScallopAV.
use strict;
use warnings;
use utf8;
use FindBin;
use lib $FindBin::Bin;
use ClamInstall;
use File::Path qw(make_path);
use File::Temp qw(tempdir);
use IO::Select;
use JSON::PP;
use POSIX qw(WNOHANG);

my ($report, $home) = @ARGV;
die "usage: $0 report home\n" unless $report && $home;
$ENV{PATH} = '/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin';

my %SIGNER = (homebrew => '927JGANW46', clamav => 'DE8Y96K9QP');
my $AGENT = 'ScallopAV-setup';
# For tests only: a fake root for system paths, a fake Intel Mac, and stopping before
# any installer is opened (exit status 3).
my $ROOT = $ENV{SCALLOPAV_TEST_ROOT} // '';
my $DRYRUN = $ENV{SCALLOPAV_SETUP_DRYRUN};

my @steps;            # { title, state (todo|doing|done|skip|fail), note }
my @log;
my $last_write = 0;
my $child = 0;
my $stopped = 0;
my $hidden = "\0";    # an argument that run() must not show
$SIG{TERM} = $SIG{INT} = $SIG{HUP} = sub { $stopped = 1; kill 'TERM', -$child, $child if $child };

sub step { push @steps, { title => $_[0], state => 'todo', note => '' }; return $#steps }
sub set  { my ($i, $state, $note) = @_; $steps[$i]{state} = $state; $steps[$i]{note} = $note // ''; show(1) }
# Adds lines to the details. Each argument is one or more lines; '' adds a blank line.
sub say_ {
    for my $text (@_) {
        (my $t = $text) =~ s/\n\z//;
        push @log, $t eq '' ? '' : map { s/\e\[[0-9;]*[A-Za-z]//gr } split /\n/, $t, -1;
    }
    show(0);
}

my %MARK = (todo => '·', doing => '→', done => '✓', skip => '✓', fail => '✗', advice => '!');
sub show {
    my ($now) = @_;
    return unless $now || time != $last_write;
    $last_write = time;
    my $text = "ScallopAV setup\n\n";
    $text .= sprintf("  %s  %s%s\n", $MARK{$_->{state}}, $_->{title}, $_->{note} ne '' ? "  ($_->{note})" : '') for @steps;
    my @tail = @log > 400 ? @log[-400 .. -1] : @log;
    $text .= "\nDetails\n" . ('-' x 60) . "\n" . join("\n", @tail) . "\n";
    if (open(my $fh, '>:encoding(UTF-8)', "$report.tmp")) {
        print $fh $text;
        close $fh;
        rename "$report.tmp", $report;
    }
}

# Runs a command, adding its output to the details. $tick is called about once a second
# and may return a note for the current step. Returns the exit status.
sub run {
    my ($i, $tick, @cmd) = @_;
    # The EICAR test string must never reach the saved log, or scans would flag the log.
    say_('$ ' . join(' ', map { $_ eq $hidden ? '(EICAR test string)' : $_ } @cmd));
    my $pid = open(my $out, '-|');
    die "fork failed: $!" unless defined $pid;
    if (!$pid) {
        setpgrp(0, 0);
        open(STDERR, '>&', \*STDOUT);
        open(STDIN, '<', '/dev/null');
        exec { $cmd[0] } @cmd or do { print "cannot run $cmd[0]: $!\n"; exit 127 };
    }
    $child = $pid;
    my $sel = IO::Select->new($out);
    my $buffer = '';
    while (1) {
        if ($sel->can_read(1)) {
            my $n = sysread($out, my $chunk, 65536);
            last unless $n;
            $buffer .= $chunk;
            # Progress bars use carriage returns; keep only the last state of each line.
            while ($buffer =~ s/\A([^\n]*)\n//) { my $l = $1; $l =~ s/.*\r(?=.)//; say_($l) }
        }
        if ($tick) { my $note = $tick->(); set($i, 'doing', $note) if defined $note }
        show(0);
    }
    say_($buffer) if $buffer ne '';
    close $out;
    $child = 0;
    my $status = $? >> 8;
    say_("(exit status $status)") if $status;
    return $status;
}

sub fail {
    my ($i, $why, @help) = @_;
    set($i, 'fail', $why);
    say_('', "Setup stopped: $why", @help);
    $_->{state} eq 'todo' and $_->{note} = 'not started' for @steps;
    show(1);
    exit 1;
}
sub check_stop { fail($_[0], 'stopped by you') if $stopped }

sub capture { my @cmd = @_; open(my $fh, '-|', @cmd) or return ''; local $/; my $t = <$fh> // ''; close $fh; return $t }

sub brew_path { my ($b) = grep { -x } map { "$ROOT$_" } '/opt/homebrew/bin/brew', '/usr/local/bin/brew'; return $b }

# Finds a release download on GitHub: (url, size) of the first asset matching $pattern.
sub latest_asset {
    my ($repo, $pattern) = @_;
    my $json = capture('/usr/bin/curl', '-fsSL', '--proto', '=https', '-A', $AGENT,
                       "https://api.github.com/repos/$repo/releases/latest");
    my $data = eval { decode_json($json) } or return;
    my ($asset) = grep { $_->{name} =~ $pattern } @{ $data->{assets} // [] };
    return $asset ? ($asset->{browser_download_url}, $asset->{size}, $data->{tag_name}) : ();
}

sub download {
    my ($i, $url, $size, $file) = @_;
    my $total = $size ? sprintf('%.0f MB', $size / 1e6) : '';
    my $tick = sub { my $got = (-s $file // 0) / 1e6; sprintf('downloading %.0f%s', $got, $total ? " of $total" : ' MB') };
    return run($i, $tick, '/usr/bin/curl', '-fsSL', '--proto', '=https', '--retry', '2', '-A', $AGENT, '-o', $file, $url) == 0 && -s $file;
}

# True if the package is signed by the expected developer and notarised by Apple.
sub trusted_package {
    my ($i, $file, $team) = @_;
    my $sig = capture('/usr/sbin/pkgutil', '--check-signature', $file);
    say_($sig);
    my $ok = $sig =~ /Notarization: trusted by the Apple notary service/
          && $sig =~ /^\s*1\. Developer ID Installer: .*\(\Q$team\E\)$/m;
    # Gatekeeper's own verdict, as macOS would give it when the package is opened.
    $ok &&= run($i, undef, '/usr/sbin/spctl', '-a', '-vv', '-t', 'install', $file) == 0;
    say_($ok ? "Signature checked: notarised, signed by developer $team." : "Signature check FAILED: expected developer $team.");
    return $ok;
}

# Opens a package in Apple's Installer and waits until the Installer quits.
sub install_package {
    my ($i, $file, $what) = @_;
    if ($DRYRUN) { say_("DRY RUN: would open $file"); show(1); exit 3 }
    say_('', "Opening the $what installer. Follow its steps; macOS will ask for an administrator",
         'name and password. When it says the installation was successful, click Close.');
    run($i, sub { 'waiting for you to finish the installer' }, '/usr/bin/open', '-W', $file);
}

# ---------------------------------------------------------------------------------------

my $s_folders = step('Create ScallopAV folders');
my $s_engine  = step('Install ClamAV');
my $s_defs    = step('Download the virus definitions');
my $s_test    = step('Check that ClamAV detects a test virus');
say_('Started ' . localtime());
show(1);

# 1. Folders and updater settings.
set($s_folders, 'doing');
my $support = ClamInstall::support_dir($home);
for my $dir ("$home/Library/Logs/ScallopAV", $support, "$support/Quarantine", ClamInstall::definitions_dir($home)) {
    make_path($dir, { error => \my $errors }) unless -d $dir;
    fail($s_folders, "could not create $dir") unless -d $dir;
    say_("ready  $dir");
}
chmod 0700, "$support/Quarantine";
my $error = ClamInstall::prepare($home);
fail($s_folders, $error) if $error;
set($s_folders, 'done');

# 2. ClamAV. On Apple silicon with macOS 15 or later, a copy from the clamav.net installer
#    is replaced by Homebrew's (the old copy is left for the user to remove; see the advice).
my @found = ClamInstall::found();
my ($use) = @found;
my $want = ClamInstall::preferred();
my $replacing = $use && $want eq 'homebrew' && !grep { $_->{kind} eq 'homebrew' } @found;
if ($use && !$replacing) {
    my $v = ClamInstall::version($use->{clamscan});
    set($s_engine, 'skip', "already installed: ClamAV $v from " . ClamInstall::source($use->{kind}));
} else {
    set($s_engine, 'doing');
    my $tmp = tempdir('scallopav-setup.XXXXXX', TMPDIR => 1, CLEANUP => 1);
    my $brew = brew_path();
    my $silicon = ClamInstall::apple_silicon();
    my $macos = ClamInstall::macos_major();
    my $use_brew = $want eq 'homebrew';
    say_(sprintf('This Mac: %s, macOS %s. Homebrew: %s.', $silicon ? 'Apple silicon' : 'Intel', $macos, $brew ? 'installed' : 'not installed'));
    say_('ClamAV from the clamav.net installer is installed. On this Mac ScallopAV uses Homebrew\'s',
         'ClamAV instead, which is built for Apple silicon and updated with Homebrew.') if $replacing;
    say_('Homebrew has no ready-made ClamAV for this Mac, so the official ClamAV installer is used.') if $brew && !$use_brew;

    if ($use_brew && !$brew) {
        $steps[$s_engine]{title} = 'Install Homebrew, then ClamAV';
        say_('', 'Installing Homebrew, the package manager that will install and update ClamAV.');
        my ($url, $size, $tag) = latest_asset('Homebrew/brew', qr/^Homebrew\.pkg$/);
        fail($s_engine, 'could not find the Homebrew installer',
             'Check the internet connection and try again, or install Homebrew from https://brew.sh') unless $url;
        say_("Homebrew $tag: $url");
        my $file = "$tmp/Homebrew.pkg";
        check_stop($s_engine);
        download($s_engine, $url, $size, $file) or fail($s_engine, 'the Homebrew download failed', 'Check the internet connection and try again.');
        check_stop($s_engine);
        trusted_package($s_engine, $file, $SIGNER{homebrew}) or fail($s_engine, 'the Homebrew installer is not correctly signed, so it was not opened',
             'Install Homebrew yourself from https://brew.sh');
        install_package($s_engine, $file, 'Homebrew');
        check_stop($s_engine);
        $brew = brew_path() or fail($s_engine, 'Homebrew was not installed',
             'The installer may have been cancelled. Choose ScallopAV > Set Up ClamAV… in the menu bar to try again.');
        say_("Homebrew installed: $brew");
    }

    if ($use_brew) {
        set($s_engine, 'doing', 'installing ClamAV with Homebrew');
        my @brew = ('/usr/bin/env', 'HOMEBREW_NO_ENV_HINTS=1', 'HOMEBREW_NO_COLOR=1', 'NONINTERACTIVE=1', $brew, 'install', 'clamav');
        my $from = @log;
        my $status = run($s_engine, sub { 'installing ClamAV with Homebrew' }, @brew);
        check_stop($s_engine);
        # Homebrew may need Apple's Command Line Tools. Install them, then try again.
        if ($status && grep { /Command Line Tools|xcode-select --install/i } @log[$from .. $#log]) {
            set($s_engine, 'doing', "installing Apple's Command Line Tools");
            say_('', "Homebrew needs Apple's Command Line Tools. A macOS window will ask to install them:",
                 'click Install and wait for it to finish (this can take 10 to 20 minutes).');
            system('/usr/bin/xcode-select', '--install');
            my $waited = 0;
            until (system('/usr/bin/xcode-select -p >/dev/null 2>&1') == 0) {
                check_stop($s_engine);
                fail($s_engine, 'the Command Line Tools were not installed') if ($waited += 5) > 3600;
                set($s_engine, 'doing', "waiting for the Command Line Tools (" . int($waited / 60) . " min)");
                sleep 5;
            }
            $status = run($s_engine, sub { 'installing ClamAV with Homebrew' }, @brew);
        }
        fail($s_engine, 'Homebrew could not install ClamAV', 'See the details above.') if $status;
        # Homebrew's install notes describe the clamd background service and its settings files.
        say_('', "Note: Homebrew's notes above, about editing settings files and starting clamd as a service,",
             'do not apply. ScallopAV scans with clamscan only when you ask, and keeps its own settings',
             'for freshclam. Nothing else needs to be done.', '');
    } else {
        say_('', 'Installing ClamAV with the official installer from clamav.net.');
        say_('On Apple silicon, macOS may ask to install Rosetta for this installer: click Install.') if $silicon;
        $steps[$s_engine]{title} = 'Install ClamAV (official installer)';
        my ($url, $size, $tag) = latest_asset('Cisco-Talos/clamav', qr/\.macos\.universal\.pkg$/);
        fail($s_engine, 'could not find the ClamAV installer',
             'Check the internet connection and try again, or download it from https://www.clamav.net/downloads') unless $url;
        say_("ClamAV $tag: $url");
        my $file = "$tmp/clamav.pkg";
        download($s_engine, $url, $size, $file) or fail($s_engine, 'the ClamAV download failed', 'Check the internet connection and try again.');
        check_stop($s_engine);
        trusted_package($s_engine, $file, $SIGNER{clamav}) or fail($s_engine, 'the ClamAV installer is not correctly signed, so it was not opened',
             'Download ClamAV yourself from https://www.clamav.net/downloads');
        install_package($s_engine, $file, 'ClamAV');
        check_stop($s_engine);
    }
    ($use) = ClamInstall::found();
    fail($s_engine, 'ClamAV was not installed', 'The installer may have been cancelled. Choose ScallopAV > Set Up ClamAV… in the menu bar to try again.') unless $use;
    set($s_engine, 'done', 'ClamAV ' . ClamInstall::version($use->{clamscan}) . ' from ' . ClamInstall::source($use->{kind}));
}
# Homebrew's ClamAV is in use, but the clamav.net copy is still installed: advise removing it.
my $remove_old = $want eq 'homebrew' && $use->{kind} eq 'homebrew' && grep { $_->{kind} eq 'official' } ClamInstall::found();
my $s_remove = $remove_old ? step('Remove the old copy of ClamAV (recommended, see the end of the details)') : undef;
set($s_remove, 'advice') if $remove_old;

# 3. Definitions, in ScallopAV's own folder: no administrator rights needed.
check_stop($s_defs);
set($s_defs, 'doing');
fail($s_defs, 'the ClamAV updater (freshclam) is missing', 'Reinstall ClamAV, then run setup again.') unless -x $use->{freshclam};
my $db = ClamInstall::definitions_dir($home);
my $status = run($s_defs, undef, $use->{freshclam}, '--stdout', '--config-file=' . ClamInstall::config_file($home), "--datadir=$db");
check_stop($s_defs);
fail($s_defs, 'freshclam could not download the definitions', 'See the details above, then try again later.')
    if $status || !ClamInstall::has_definitions($home);
set($s_defs, 'done');

# 4. Scan the standard EICAR test string from memory. It is split here so that this
#    file is not itself detected.
set($s_test, 'doing');
my $test = join '', 'X5O!P%@AP[4\PZX54(P^)7CC)7}$', 'EICAR-STANDARD-ANTIVIRUS', '-TEST-FILE!$H+H*';
$hidden = $test;
# The test string is piped to clamscan, so it is never written to disk.
my $found = run($s_test, undef, '/bin/sh', '-c', 'printf %s "$1" | "$2" --stdout --no-summary --database="$3" -',
                'sh', $test, $use->{clamscan}, $db);
fail($s_test, 'ClamAV did not detect the test virus', 'See the details above.') unless $found == 1;
say_('ClamAV detected the EICAR test string. This is a harmless file made for testing.');
set($s_test, 'done');

say_('', 'Setup is complete. ScallopAV is ready to scan.');
say_('', 'ScallopAV now uses ClamAV from Homebrew, so the copy from the clamav.net installer is no',
     'longer needed. Keeping both is harmless but wastes space and can be confusing.', '',
     ClamInstall::removal_advice()) if $remove_old;
say_('', 'Finished ' . localtime());
show(1);
exit 0;
