package utils::mail_utils;
use strict;
use warnings;
use utf8;
use File::Spec;
use File::Basename qw(dirname);
use File::Path qw(make_path);
use Cwd qw(abs_path);
use FindBin;
use Encode qw(encode_utf8 decode_utf8);
use MIME::Base64 qw(encode_base64 decode_base64);
use utils::tenant_vault qw(resolver_tabla_por_paciente);

# ==============================================================================
# OSpulso / SDM 2.0 - Motor Unificado de Envío de Correos Clínicos (MIME::Lite)
# Basado en el mismo método y librerías de views/comunicacion_masiva.pl ->
# api/despachar_lote_correos_api.pl, con blindaje anti exit-256 en cPanel/Exim:
#   1. Remitente autorizado local: From => 'notificaciones@ospulso.com'
#      (nunca correos externos como @gmail.com que Exim rechaza con exit 256).
#   2. Reply-To opcional hacia el correo real de la clínica (para respuestas).
#   3. Asunto codificado RFC-2047 (=?UTF-8?B?...?=) para tildes y eñes limpias.
#   4. Sin `use open qw(:std :utf8)` en este módulo para no corromper el pipe
#      binario de /usr/lib/sendmail ni adjuntos application/pdf.
# ==============================================================================

my $AUTHORIZED_FROM = 'notificaciones@ospulso.com';

sub _root_dir {
    my $dir = abs_path(File::Spec->catdir(dirname(__FILE__), '..'));
    return $dir if defined $dir && -d $dir;
    return File::Spec->catdir($FindBin::Bin, '..');
}

sub _clean_header_val {
    my ($v) = @_;
    return '' unless defined $v;
    $v =~ s/[\r\n\0]+/ /g;
    $v =~ s/^\s+|\s+$//g;
    return $v;
}

sub _es_correo_valido {
    my ($addr) = @_;
    return 0 unless defined $addr;
    $addr =~ s/^\s+|\s+$//g;
    return ($addr =~ /^[^\s\@,;<>]+\@[^\s\@,;<>]+\.[^\s\@,;<>]{2,}$/) ? 1 : 0;
}

sub _encode_rfc2047_subject {
    my ($subj) = @_;
    $subj = _clean_header_val($subj);
    return '' if $subj eq '';
    my $bytes = utf8::is_utf8($subj) ? encode_utf8($subj) : $subj;
    return $bytes if $bytes =~ /^[\x20-\x7E]+$/;
    my $b64 = encode_base64($bytes, '');
    return "=?UTF-8?B?$b64?=";
}

sub _escape_html {
    my ($s) = @_;
    return '' unless defined $s;
    $s =~ s/&/&amp;/g;
    $s =~ s/</&lt;/g;
    $s =~ s/>/&gt;/g;
    $s =~ s/"/&quot;/g;
    $s =~ s/'/&#39;/g;
    return $s;
}

sub construir_mailto {
    my ($para, $asunto, $cuerpo_txt) = @_;
    my $enc = sub {
        my ($s) = @_;
        $s = '' unless defined $s;
        my $b = utf8::is_utf8($s) ? encode_utf8($s) : $s;
        $b =~ s/([^A-Za-z0-9\-_.~])/sprintf('%%%02X', ord($1))/ge;
        return $b;
    };
    return 'mailto:' . $enc->($para)
        . '?subject=' . $enc->($asunto)
        . '&body='    . $enc->($cuerpo_txt);
}

sub guardar_pdf_base64 {
    my ($pdf_b64_raw, $pdf_fname_in, $id_paciente) = @_;
    my $fname = _clean_header_val($pdf_fname_in || 'Documento_OSpulso.pdf');
    $fname =~ s/[^A-Za-z0-9_\-\.]/_/g;
    $fname .= '.pdf' unless $fname =~ /\.pdf$/i;

    return { saved => 0, path => '', filename => $fname } unless defined $pdf_b64_raw && $pdf_b64_raw ne '';

    my $clean = $pdf_b64_raw;
    $clean =~ s/^data:application\/pdf[^,]*,//i;
    $clean =~ s/\s+//g;
    my $pdf_bytes = eval { decode_base64($clean) } || '';

    if (length($pdf_bytes) > 100 && length($pdf_bytes) <= 8 * 1024 * 1024 && substr($pdf_bytes, 0, 5) eq '%PDF-') {
        my $pac_dir_id = (defined $id_paciente && $id_paciente =~ /^[\w\-]+$/) ? $id_paciente : 'general';
        my $dest_dir = File::Spec->catdir(_root_dir(), 'dat', 'adjuntos_crm', $pac_dir_id);
        make_path($dest_dir) unless -d $dest_dir;
        my $cand_path = File::Spec->catfile($dest_dir, $fname);
        if (open(my $fho, '>:raw', $cand_path)) {
            print $fho $pdf_bytes;
            close($fho);
            return { saved => 1, path => $cand_path, filename => $fname };
        }
    }
    return { saved => 0, path => '', filename => $fname };
}

sub buscar_ultimo_destinatario {
    my ($id_paciente, $folio, $prefijo_asunto) = @_;
    return '' unless defined $folio && $folio ne '';
    my $hist_file = resolver_tabla_por_paciente($id_paciente // '', '', 'historial_correos.dat', dat_dir => File::Spec->catdir(_root_dir(), 'dat'));
    return '' unless -e $hist_file;

    my $ultimo = '';
    my $fol_q  = quotemeta($folio);
    my $pref_q = (defined $prefijo_asunto && $prefijo_asunto ne '') ? quotemeta($prefijo_asunto) : '';

    if (open(my $fh, '<:encoding(UTF-8)', $hist_file)) {
        while (my $l = <$fh>) {
            chomp $l;
            next if $l =~ /^\s*$/;
            my @c = split /\|/, $l, -1;
            next unless @c >= 5;
            if (defined $id_paciente && $id_paciente ne '' && ($c[1] // '') ne $id_paciente) {
                next;
            }
            my $asunto_col = $c[3] // '';
            my $cuerpo_col = $c[4] // '';
            next unless ($asunto_col =~ /$fol_q/i || $cuerpo_col =~ /$fol_q/i);
            if ($pref_q ne '' && $asunto_col !~ /$pref_q/i && $cuerpo_col !~ /$pref_q/i) {
                next;
            }
            if ($cuerpo_col =~ /Destinatario:\s*([^\s|<;,]+@[^\s|<;,]+)/i) {
                $ultimo = $1;
            }
        }
        close($fh);
    }
    return $ultimo;
}

sub render_pill_correo_tier2 {
    my ($ultimo_dest, $paciente_correo, $onclick_fn, $pill_id, $txt_id) = @_;
    $ultimo_dest     //= '';
    $paciente_correo //= '';
    $onclick_fn      ||= 'abrirModalCorreoDoc()';
    $pill_id         ||= 'pill-email-doc';
    $txt_id          ||= 'pill-email-texto';

    my $ult_e = _escape_html($ultimo_dest);
    my $cor_e = _escape_html($paciente_correo);

    if ($ultimo_dest ne '') {
        return qq{<button type="button" id="$pill_id" class="doc-meta-pill doc-pill-action is-sent" onclick="$onclick_fn" title="Enviado por correo con PDF adjunto. Clic para reenviar o cambiar destinatario."><i class="bi bi-envelope-check-fill"></i><span id="$txt_id">Enviado a $ult_e</span></button>};
    } elsif ($paciente_correo ne '') {
        return qq{<button type="button" id="$pill_id" class="doc-meta-pill doc-pill-action is-email-ready" onclick="$onclick_fn" title="Enviar este documento con PDF adjunto al correo del paciente"><i class="bi bi-envelope-paper-fill"></i><span id="$txt_id">Enviar a $cor_e</span></button>};
    }
    return qq{<button type="button" id="$pill_id" class="doc-meta-pill doc-pill-action is-warn" onclick="$onclick_fn" title="Capturar correo del paciente para enviar documento con PDF adjunto"><i class="bi bi-envelope-plus-fill"></i><span id="$txt_id">Enviar a destinatario</span></button>};
}

sub enviar_correo_documento {
    my (%args) = @_;
    my $para         = _clean_header_val($args{to} // $args{para} // '');
    my $reply_to     = _clean_header_val($args{reply_to} // '');
    my $asunto       = _clean_header_val($args{subject} // $args{asunto} // 'Documento Clínico OSpulso');
    my $html_body    = defined $args{html_body} ? $args{html_body} : '';
    my $text_body    = defined $args{text_body} ? $args{text_body} : '';
    my $pdf_base64   = $args{pdf_base64} // '';
    my $pdf_filename = $args{pdf_filename} // 'Documento_OSpulso.pdf';
    my $extra_pdfs   = (ref($args{attachments}) eq 'ARRAY') ? $args{attachments} : [];
    my $id_paciente  = $args{id_paciente} // '0';
    my $resumen_log  = _clean_header_val($args{resumen_log} // $asunto);

    unless (_es_correo_valido($para)) {
        return {
            ok  => 0,
            msg => "El correo destinatario no es válido ($para).",
        };
    }

    my @saved_pdfs;
    if (@$extra_pdfs) {
        for my $att (@$extra_pdfs) {
            next unless ref($att) eq 'HASH';
            my $pi = guardar_pdf_base64($att->{pdf_base64} // '', $att->{pdf_filename} // 'Documento.pdf', $id_paciente);
            push @saved_pdfs, $pi if $pi->{saved} && $pi->{path} ne '' && -f $pi->{path};
        }
    } elsif ($pdf_base64 ne '') {
        my $pi = guardar_pdf_base64($pdf_base64, $pdf_filename, $id_paciente);
        push @saved_pdfs, $pi if $pi->{saved} && $pi->{path} ne '' && -f $pi->{path};
    }

    my $pdf_count = scalar @saved_pdfs;
    my $first_fname = $pdf_count ? $saved_pdfs[0]{filename} : _clean_header_val($pdf_filename);
    my $all_fnames_str = $pdf_count ? join(', ', map { $_->{filename} } @saved_pdfs) : '';
    my $mailto_url = construir_mailto($para, $asunto, $text_body);

    my $has_mime_lite = eval "use MIME::Lite; 1;";
    unless ($has_mime_lite) {
        return {
            ok               => 0,
            local_fallback   => 1,
            smtp_unavailable => 1,
            recipient        => $para,
            pdf_saved        => $pdf_count ? 1 : 0,
            pdf_count        => $pdf_count,
            pdf_filename     => $first_fname,
            mailto_url       => $mailto_url,
            msg              => 'El módulo MIME::Lite no está instalado en este servidor local (XAMPP). Se descargaron los PDF exactos para enviarlos desde tu cliente de correo.',
        };
    }

    my $subj_hdr = _encode_rfc2047_subject($asunto);
    my $html_octets = utf8::is_utf8($html_body) ? encode_utf8($html_body) : $html_body;

    my %hdrs = (
        From    => $AUTHORIZED_FROM,
        To      => $para,
        Subject => $subj_hdr,
    );
    $hdrs{'Reply-To'} = $reply_to if _es_correo_valido($reply_to);

    my $send_ok = 0;
    my $send_err = '';

    eval {
        my $msg;
        if (@saved_pdfs) {
            $msg = MIME::Lite->new(
                %hdrs,
                Type => 'multipart/mixed',
            );
            $msg->attach(
                Type     => 'text/html; charset=UTF-8',
                Data     => $html_octets,
                Encoding => 'quoted-printable',
            );
            for my $sp (@saved_pdfs) {
                $msg->attach(
                    Type        => 'application/pdf',
                    Path        => $sp->{path},
                    Filename    => $sp->{filename},
                    Disposition => 'attachment',
                );
            }
        } else {
            $msg = MIME::Lite->new(
                %hdrs,
                Type     => 'text/html; charset=UTF-8',
                Data     => $html_octets,
                Encoding => 'quoted-printable',
            );
        }

        # Intento 1: sendmail con envelope sender autorizado (-f notificaciones@ospulso.com) para evitar exit 256 en cPanel/Exim
        my $ok1 = eval { $msg->send('sendmail', FromSender => $AUTHORIZED_FROM); 1; };
        if (!$ok1) {
            # Intento 2: despacho estándar de MIME::Lite (idéntico a api/despachar_lote_correos_api.pl)
            $msg->send;
        }
        $send_ok = 1;
    };
    $send_err = $@ ? "$@" : '';
    $send_err =~ s/[\r\n\|]+/ /g;

    if ($send_ok) {
        my $hist_file = resolver_tabla_por_paciente($id_paciente // '', '', 'historial_correos.dat', dat_dir => File::Spec->catdir(_root_dir(), 'dat'), auto_create => 1);
        my @lt = localtime();
        my $f_env = sprintf('%04d-%02d-%02d %02d:%02d:%02d', $lt[5]+1900, $lt[4]+1, $lt[3], $lt[2], $lt[1], $lt[0]);
        my $id_cor = time();
        my $s_asunto = $asunto; $s_asunto =~ s/\|/ /g;
        my $s_body = "Destinatario: $para | $resumen_log";
        $s_body =~ s/\|/ - /g;
        my $adj_lbl = $all_fnames_str;
        if (open(my $fhl, '>>:encoding(UTF-8)', $hist_file)) {
            print $fhl "$id_cor|" . ($id_paciente || '0') . "|$f_env|$s_asunto|$s_body|$adj_lbl\n";
            close($fhl);
        }
        return {
            ok           => 1,
            sent         => 1,
            recipient    => $para,
            pdf_attached => $pdf_count ? 1 : 0,
            pdf_count    => $pdf_count,
            pdf_filename => $first_fname,
            pdf_files    => [ map { $_->{filename} } @saved_pdfs ],
            msg          => "Enviado correctamente a $para" . ($pdf_count ? " con $pdf_count archivo(s) PDF adjunto(s) ($all_fnames_str)." : '.'),
        };
    }

    return {
        ok               => 0,
        local_fallback   => 1,
        smtp_unavailable => 1,
        recipient        => $para,
        pdf_saved        => $pdf_count ? 1 : 0,
        pdf_count        => $pdf_count,
        pdf_filename     => $first_fname,
        mailto_url       => $mailto_url,
        msg              => "No se pudo despachar por SMTP ($send_err). Se descargaron los PDF exactos para enviarlos desde tu cliente de correo.",
    };
}

1;
