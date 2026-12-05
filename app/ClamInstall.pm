# Finds the ClamAV installations ScallopAV supports, and ScallopAV's own definitions folder.
# Every part of the app uses this module, so they all agree on which ClamAV is in use.
package ClamInstall;
use strict;
use warnings;
use Cwd ();
use File::Path qw(make_path);

# For tests: prefixed to system paths.
my $ROOT = $ENV{SCALLOPAV_TEST_ROOT} // '';

my %LABEL = (homebrew => 'Homebrew', official => 'ClamAV.net installer');

sub _capture { open(my $fh, '-|', @_) or return ''; local $/; my $t = <$fh> // ''; close $fh; return $t }

# For tests, SCALLOPAV_TEST_INTEL=1 and SCALLOPAV_TEST_MACOS=<major> pretend to be another Mac.
sub apple_silicon {
    return 0 if $ENV{SCALLOPAV_TEST_INTEL};
    return _capture('/usr/sbin/sysctl', '-n', 'hw.optional.arm64') =~ /^1/ ? 1 : 0;
}
sub macos_major {
    return $ENV{SCALLOPAV_TEST_MACOS} if $ENV{SCALLOPAV_TEST_MACOS};
    return (_capture('/usr/bin/sw_vers', '-productVersion') =~ /^(\d+)/)[0] // 0;
}

# The installation this Mac should have. Homebrew publishes ready-made ClamAV only for
# Apple silicon with macOS 15 or later (checked 2026-12-04); elsewhere it would compile it.
# The clamav.net programs are universal, but on Apple silicon its installer needs Rosetta.
sub preferred { return apple_silicon() && macos_major() >= 15 ? 'homebrew' : 'official' }

# How to remove the clamav.net installation: a sentence and the Terminal commands.
sub removal_advice {
    my @receipts = $ROOT ? ('com.cisco.ClamAV.programs')
                         : grep { /^com\.cisco\.ClamAV\./ } split /\n/, _capture('/usr/sbin/pkgutil', '--pkgs');
    return "To remove the copy of ClamAV from the clamav.net installer, open Terminal and run\n"
         . "these commands. macOS asks for your administrator password; nothing is shown as you type it.\n\n"
         . "     sudo rm -rf /usr/local/clamav\n"
         . join('', map { "     sudo pkgutil --forget $_\n" } @receipts)
         . "\nScallopAV's virus definitions and quarantine are kept elsewhere and are not affected.\n"
         . "Rosetta, which macOS may have installed for that installer, can stay: it does nothing\n"
         . "unless an app built for Intel Macs runs.\n";
}

# Returns the installations found, best first: Homebrew, then the clamav.net installer.
# ScallopAV uses the first. New installs use Homebrew where possible (see setup.pl),
# but an existing clamav.net install is used as it is.
# Each is a hash of kind, label, clamscan, freshclam.
sub found {
    my @found;
    # Homebrew uses /opt/homebrew on Apple silicon and /usr/local on Intel. Only programs that
    # Homebrew installed count, so a copy built by hand in /usr/local is not mistaken for it.
    for my $prefix ('/opt/homebrew', '/usr/local') {
        my $clam = "$ROOT$prefix/bin/clamscan";
        next unless -x $clam;
        my $real = Cwd::realpath($clam) // '';
        next unless $real =~ m{/Cellar/clamav/};
        push @found, _entry('homebrew', $clam, "$ROOT$prefix/bin/freshclam");
        last;
    }
    # The clamav.net package always installs here.
    my $official = "$ROOT/usr/local/clamav";
    if (-x "$official/bin/clamscan") {
        my ($fresh) = grep { -x } "$official/bin/freshclam", "$official/sbin/freshclam";
        push @found, _entry('official', "$official/bin/clamscan", $fresh // "$official/bin/freshclam");
    }
    return @found;
}

sub _entry {
    my ($kind, $clam, $fresh) = @_;
    return { kind => $kind, label => $LABEL{$kind}, clamscan => $clam, freshclam => $fresh };
}

# "1.5.5", or "" if the program cannot be run.
sub version {
    my ($clam) = @_;
    return '' unless $clam && -x $clam;
    open(my $fh, '-|', $clam, '--version') or return '';
    my $out = <$fh> // '';
    close $fh;
    return $out =~ /^ClamAV ([\d.]+)/ ? $1 : '';
}

sub label { return $LABEL{$_[0]} // $_[0] }

# For sentences: "from Homebrew", "from the ClamAV.net installer".
sub source { return $_[0] eq 'official' ? 'the ClamAV.net installer' : label($_[0]) }

# ScallopAV keeps its own definitions and updater settings, so neither install needs
# a settings file, a system folder or administrator rights.
sub support_dir     { return "$_[0]/Library/Application Support/ScallopAV" }
sub definitions_dir { return support_dir($_[0]) . '/Definitions' }
sub config_file     { return support_dir($_[0]) . '/freshclam.conf' }

# Creates the definitions folder and writes the updater settings. Returns an error or "".
sub prepare {
    my ($home) = @_;
    my $dir = definitions_dir($home);
    make_path($dir, { error => \my $errors }) unless -d $dir;
    return "Could not create the folder: $dir" unless -d $dir;
    my $conf = config_file($home);
    my $text = "# Written by ScallopAV each time it starts. Changes are overwritten.\n"
             . "# The definitions folder is given to freshclam with --datadir.\n"
             . "DatabaseMirror database.clamav.net\n";
    my $current = '';
    if (open(my $in, '<', $conf)) { local $/; $current = <$in> // ''; close $in }
    return '' if $current eq $text;
    open(my $out, '>', "$conf.tmp") or return "Could not write $conf: $!";
    print $out $text;
    close $out or return "Could not write $conf: $!";
    rename "$conf.tmp", $conf or return "Could not write $conf: $!";
    return '';
}

# True when the definitions folder holds a main and a daily database.
sub has_definitions {
    my ($home) = @_;
    my $dir = definitions_dir($home);
    return (grep { -s "$dir/main.$_" } 'cvd', 'cld') && (grep { -s "$dir/daily.$_" } 'cvd', 'cld') ? 1 : 0;
}

1;
