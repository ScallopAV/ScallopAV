#!/usr/bin/perl
# Lists quarantined files, puts them back where they came from, or deletes them for good.
# Usage: restore.pl list QUARANTINEDIR
#        restore.pl restore QUARANTINEDIR NAME...
#        restore.pl delete QUARANTINEDIR NAME...
use strict;
use warnings;
use File::Basename qw(dirname);
use File::Copy qw(move);
use File::Path qw(make_path);

$| = 1;
my ($action, $dir, @names) = @ARGV;
die "usage: $0 list|restore|delete quarantinedir [name...]\n" unless $dir && ($action // '') =~ /^(?:list|restore|delete)$/;

# manifest.tsv columns: time, quarantined name, signature, original path, original permissions
my (@lines, %entry);
if (open(my $fh, '<', "$dir/manifest.tsv")) {
    @lines = <$fh>;
    close $fh;
}
for (@lines) {
    chomp(my $line = $_);
    my ($stamp, $name, $signature, $original, $perm) = split /\t/, $line;
    next unless defined $original && $name !~ m{/} && $original =~ m{^/};
    $entry{$name} = { stamp => $stamp, signature => $signature, original => $original, perm => $perm };
}

if ($action eq 'list') {
    for my $name (sort keys %entry) {
        print join("\t", $name, @{ $entry{$name} }{qw(signature stamp original)}), "\n" if -f "$dir/$name";
    }
    exit 0;
}

# A free name next to the original, so that nothing is ever overwritten.
sub free_path {
    my ($path) = @_;
    return $path unless -e $path || -l $path;
    my ($stem, $ext) = $path =~ m{^(.*?[^/])(\.[^./]*)?$};
    $ext //= '';
    my $n = 1;
    my $candidate;
    do { $candidate = "$stem (restored " . $n++ . ")$ext" } while -e $candidate || -l $candidate;
    return $candidate;
}

my ($failed, %done) = (0);
if ($action eq 'delete') {
    for my $name (@names) {
        my $item = $entry{$name};
        if (!$item || !-f "$dir/$name") { print "FAILED    not found in quarantine: $name\n"; $failed++; next }
        if (unlink "$dir/$name") {
            $done{$name} = 1;
            print "DELETED   $item->{original}\n          detected as $item->{signature}\n";
        } else { print "FAILED    $item->{original} ($!)\n"; $failed++ }
    }
}
for my $name ($action eq 'restore' ? @names : ()) {
    my $item = $entry{$name};
    if (!$item || !-f "$dir/$name") { print "FAILED    not found in quarantine: $name\n"; $failed++; next }
    my $original = $item->{original};
    if ($original =~ m{^(/Volumes/[^/]+)/} && !-d $1) {
        print "FAILED    connect the drive $1 first: $original\n"; $failed++; next;
    }
    my $parent = dirname($original);
    make_path($parent, { error => \my $errors }) unless -d $parent;
    if (!-d $parent) { print "FAILED    cannot create the folder: $parent\n"; $failed++; next }
    my $dest = free_path($original);
    chmod 0600, "$dir/$name";
    if (move("$dir/$name", $dest)) {
        my $perm = ($item->{perm} // '') =~ /^[0-7]{3,4}$/ ? oct($item->{perm}) & 0777 : 0644;
        chmod $perm, $dest;
        $done{$name} = 1;
        print "RESTORED  $dest\n          detected earlier as $item->{signature}\n";
        print "          (a file already existed at the original name)\n" if $dest ne $original;
    } else {
        print "FAILED    $original ($!)\n"; $failed++;
        chmod 0400, "$dir/$name";
    }
}

if (%done) {
    open(my $out, '>', "$dir/manifest.tsv.tmp") or die "cannot update the manifest: $!\n";
    print $out grep { !$done{ (split /\t/)[1] // '' } } @lines;
    close $out or die "cannot update the manifest: $!\n";
    rename "$dir/manifest.tsv.tmp", "$dir/manifest.tsv" or die "cannot update the manifest: $!\n";
    print "\nScanning a restored file will flag it again.\n" if $action eq 'restore';
}
exit($failed ? 1 : 0);
