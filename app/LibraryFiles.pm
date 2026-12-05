# Rules for the quarantine folder and for Photos, iPhoto, Music, iTunes and TV libraries.
package LibraryFiles;
use strict;
use warnings;
use Cwd ();

my $QUARANTINE = qr{/Library/Application Support/ScallopAV/Quarantine(?:/|$)}i;
my $PACKAGE = 'photoslibrary|photolibrary|migratedphotolibrary|musiclibrary|tvlibrary';
# Library databases: not scanned unless the user includes media libraries.
my $DATABASE = qr{(?:\.(?:$PACKAGE)(?:/|$))|(?:\.(?:itl|itdb)$)|(?:/iTunes (?:Music )?Library\.xml$)}i;
# Media folders managed by Music, iTunes and TV: scanned, but only to be changed in those apps.
my $MANAGED = qr{/iTunes/iTunes (?:Media|Music)/|/Music/Music/Media(?:\.localized)?/|/TV/Media(?:\.localized)?/}i;

# Test the path as given and with symbolic links resolved.
sub _matches {
    my ($path, $pattern) = @_;
    return 1 if $path =~ $pattern;
    my $real = eval { Cwd::realpath($path) };
    return defined $real && $real =~ $pattern ? 1 : 0;
}

sub is_quarantine { return _matches($_[0], $QUARANTINE) }
sub is_database   { return _matches($_[0], $DATABASE) }
sub is_library    { return _matches($_[0], $DATABASE) || _matches($_[0], $MANAGED) }

# clamscan options that keep protected places out of a recursive scan.
sub exclusions {
    my ($include_media) = @_;
    my @options = ('--exclude-dir=/Library/Application Support/ScallopAV/Quarantine');
    unless ($include_media) {
        push @options,
            '--exclude-dir=\.([Pp]hotos[Ll]ibrary|[Pp]hoto[Ll]ibrary|[Mm]igratedphotolibrary|[Mm]usiclibrary|[Tt]vlibrary)(/|$)',
            '--exclude=\.([Ii][Tt][Ll]|[Ii][Tt][Dd][Bb])$',
            '--exclude=/iTunes (Music )?Library\.xml$';
    }
    return @options;
}

sub advice {
    return <<'TEXT';
Quarantine and Delete are turned off for media library items, because changing
files behind the app's back can damage the library.

What to do:
1. Do not open, preview or play the suspect item.
2. Back up the library before changing it.
3. Remove the item inside its own app:
   Photos: find it (the library renames files, so compare dates and type),
   delete it, then open Recently Deleted and delete it there too.
   iPhoto: move it to the iPhoto Trash, then choose iPhoto > Empty Trash.
   Music or iTunes: find the track by name, choose Delete from Library,
   move the file to the Trash, then empty the Trash.
   TV: delete the item from the library, then empty the Trash.
4. If a database file itself is reported, do not remove it by hand. Restore the
   library from a clean backup, or use the app's own repair tools.
5. Scan again with Include media libraries selected to confirm it is gone.
TEXT
}

1;
