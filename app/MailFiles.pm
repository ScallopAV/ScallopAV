# Recognises mail storage, which must never be quarantined or deleted as a whole file.
package MailFiles;
use strict;
use warnings;
use Encode qw(decode encode);

sub is_mail {
    my ($path) = @_;
    return 1 if $path =~ m{/Library/Mail/}i;
    return 1 if $path =~ m{/Thunderbird/Profiles/[^/]+/(?:Imap)?Mail/}i;
    return 1 if $path =~ m{\.(?:mbox|mbx|emlx|pst|ost|olm)(?:/|$)}i;
    # Mailboxes often have no extension, so look for the mbox "From " separator and headers.
    return 0 unless -f $path && open(my $fh, '<:raw', $path);
    read($fh, my $head, 8192);
    close $fh;
    return defined $head
        && $head =~ /\AFrom [^\n]*\d{4}[^\n]*\n/
        && $head =~ /^(?:From|Subject|Date|Return-Path|Received|Message-ID|MIME-Version|X-[\w-]+):/mi ? 1 : 0;
}

# Sender, date and subject of a single-message file, to help find it in the mail app.
sub message_details {
    my ($path) = @_;
    return () unless $path =~ /\.emlx$/i && open(my $fh, '<:raw', $path);
    read($fh, my $head, 65536);
    close $fh;
    return () unless defined $head;
    $head =~ s/\r//g;
    $head =~ s/\A\s*\d+\s*\n//;          # emlx files start with a byte count
    $head =~ s/\n\n.*//s;                # keep the headers only
    $head =~ s/\n[ \t]+/ /g;             # join folded lines
    my @details;
    for my $name (qw(From Date Subject)) {
        next unless $head =~ /^$name:[ \t]*(.*)$/mi;
        my $value = $1;
        my $text = eval { decode('MIME-Header', $value) };
        $text = $value unless defined $text;
        $text =~ s/[\x00-\x1f\x7f]/?/g;
        push @details, "$name: " . encode('UTF-8', substr($text, 0, 200));
    }
    return @details;
}

sub advice {
    return <<'TEXT';
Quarantine and Delete are turned off for mail files, because acting on the file
could remove clean messages or put your mail app out of sync.

What to do:
1. Do not open attachments or click links in the suspect message.
2. Find the message in your mail app (use the details above, if listed).
   A mailbox (mbox) report does not say which message is infected, so check
   recent or unexpected messages that have attachments.
3. Delete the message, then empty the Trash.
   Apple Mail: Mailbox > Erase Deleted Items.
   Thunderbird: also use File > Compact Folders.
4. Scan again to confirm the threat is gone.
5. If you already opened the attachment, run Scan My Mac. If you entered a
   password after clicking a link, change that password.
TEXT
}

1;
