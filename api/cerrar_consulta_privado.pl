#!/usr/bin/perl
use cPanelUserConfig;
use strict;
use warnings;
use utf8;
use CGI qw(-utf8);
use JSON qw(encode_json decode_json);
use JSON::PP ();
use Encode qw(encode_utf8);
use FindBin;
use File::Spec;
use Fcntl qw(:flock);
use MIME::Base64 qw(decode_base64);
use lib "$FindBin::Bin/..";

use Encode qw(decode encode);
require File::Spec->catfile($FindBin::Bin, '..', 'auth', 'check_session.pl');
require File::Spec->catfile($FindBin::Bin, '..', 'utils', 'catalogo_org_utils.pl');
use utils::db_manager qw(guardar_registro actualizar_archivo);
use utils::tenant_vault qw(resolver_tabla_por_paciente);

# Rutina Canónica de Saneamiento y Desenredo Multi-Capa UTF-8
sub fix_utf8 {
    my ($str) = @_;
    return '' unless defined $str;
    
    for (1..4) {
        last unless $str =~ /Ã[\x80-\xFF]|Â[\x80-\xFF]|â€|Ãƒ|Ã‚/;
        my $decoded = eval { Encode::decode("UTF-8", Encode::encode("iso-8859-1", $str)) };
        if (defined $decoded && length($decoded)) {
            $str = $decoded;
        } else {
            last;
        }
    }
    
    $str =~ s/Ã¡/á/g;
    $str =~ s/Ã©/é/g;
    $str =~ s/Ã­/í/g;
    $str =~ s/Ã³/ó/g;
    $str =~ s/Ãº/ú/g;
    $str =~ s/Ã±/ñ/g;
    $str =~ s/Ã‘/Ñ/g;
    $str =~ s/Â°/°/g;
    $str =~ s/Â¿/¿/g;
    $str =~ s/Â¡/¡/g;
    $str =~ s/â€¢/•/g;
    $str =~ s/â€”/—/g;
    $str =~ s/â€“/–/g;
    
    return $str;
}

my $q = CGI->new;
my $session_data = check_session($q);

binmode(STDOUT, ":encoding(UTF-8)");
binmode(STDIN,  ":encoding(UTF-8)");

print $q->header(-type => 'application/json; charset=UTF-8');

unless ($session_data->{session_ok}) {
    print encode_json({ ok => JSON::false, msg => 'Sesión expirada' });
    exit;
}

my %payload;
foreach my $p ($q->multi_param) {
    my @v = $q->multi_param($p);
    my $val = scalar(@v) > 1 ? \@v : $v[0];
    if (!ref($val)) {
        utf8::decode($val) if !utf8::is_utf8($val);
        $val = fix_utf8($val);
    }
    $payload{$p} = $val;
}
if ($payload{medicamentos_json}) { eval { $payload{medicamentos} = decode_json(encode_utf8($payload{medicamentos_json})); }; }

my $id_cita = $q->param('id_cita') || $payload{id_cita} || '';
my $id_paciente = $q->param('id_paciente') || $q->param('id') || $payload{id_paciente} || '';
my $id_medico = $session_data->{id_medico} || 'DOC-000';

$id_cita =~ s/^\s+|\s+$//g;
$id_paciente =~ s/^\s+|\s+$//g;

if (!$id_paciente) {
    print encode_json({ ok => JSON::false, msg => 'Falta id_paciente' });
    exit;
}

my $id_consulta = '';
my $org_sess_priv = $session_data->{id_empresa} // '0';
my $consultas_file = resolver_tabla_por_paciente($id_paciente, $org_sess_priv, 'consultas_clinicas.dat', auto_create => 1);

if ($id_cita && $id_cita ne '') {
    if (-e $consultas_file && open my $fh_search, '<:encoding(UTF-8)', $consultas_file) {
        my $hdr = <$fh_search>;
        while(<$fh_search>) {
            chomp;
            my @c = split /\|/, $_, -1;
            if ($c[2] eq $id_cita) {
                $id_consulta = $c[0];
                last;
            }
        }
        close $fh_search;
    }
}
if (!$id_consulta) {
    $id_consulta = 'CONS-' . time() . '-' . int(rand(1000));
}
$payload{id_consulta} = $id_consulta;

# Lógica de Fecha de Hoy
my ($sec,$min,$hour,$mday,$mon,$year) = localtime();
my $hoy_fecha = sprintf("%04d-%02d-%02d", $year+1900, $mon+1, $mday);
my $hoy_hora  = sprintf("%02d:%02d", $hour, $min);

# Directorio para firmas físicas si aplica consentimiento
my $firmas_dir = File::Spec->catdir($FindBin::Bin, '..', 'uploads', 'firmas');
my $id_consentimiento_ref = 'CNS-' . time() . '-' . int(rand(1000));


# --- 1.0 GESTIÓN Y AISLAMIENTO ESTRICTO DE RECETA MÉDICA ---
my $requiere_receta = $q->param('requiere_receta') || $payload{requiere_receta} || '0';
my $receta_json = $q->param('receta_json') || $payload{receta_json} || '';
my @meds_list = ();

if ($requiere_receta eq '1' && $receta_json && $receta_json ne '[]' && $receta_json ne '{}') {
    eval {
        my $decoded = decode_json(encode_utf8($receta_json));
        if (ref($decoded) eq 'ARRAY') {
            @meds_list = grep { 
                ($_->{generico} && $_->{generico} !~ /^\s*$/) || 
                ($_->{comercial} && $_->{comercial} !~ /^\s*$/) 
            } @$decoded;
        }
    };
}

my $recetas_file = resolver_tabla_por_paciente($id_paciente, $org_sess_priv, 'recetas.dat', auto_create => 1);
my $recetas_cabecera = "id_receta|id_consulta|id_paciente|id_medico|fecha|folio|diagnostico|payload_json";

if ($requiere_receta eq '1' && @meds_list > 0) {
    # Sí tiene receta válida y medicamentos expedidos en esta consulta
    $payload{requiere_receta} = '1';
    $payload{medicamentos} = \@meds_list;
    my $clean_receta_json = encode_json(\@meds_list);
    $payload{receta_json} = $clean_receta_json;

    my $id_receta = 'REC-' . time() . '-' . int(rand(1000));
    my $folio_receta = $q->param('receta_folio') || $payload{receta_folio} || "REC-$hoy_fecha-" . int(rand(9000)+1000);
    my $diag_receta  = $payload{diagnostico_principal} || $payload{clave_diagnostico_cie10} || 'Sin diagnóstico';
    my $r_json_clean = $clean_receta_json;
    $r_json_clean =~ s/\r|\n/\\n/g;

    my $linea_rec = join('|', $id_receta, $id_consulta, $id_paciente, $id_medico, $hoy_fecha, $folio_receta, $diag_receta, $r_json_clean);

    my @recetas_lineas = ();
    my $rec_encontrada = 0;
    if (-e $recetas_file && open my $fhr, '<:encoding(UTF-8)', $recetas_file) {
        my $h = <$fhr>;
        $recetas_cabecera = $h ? $h : "$recetas_cabecera\n";
        chomp $recetas_cabecera;
        while (my $lr = <$fhr>) {
            chomp $lr;
            next if $lr =~ /^\s*$/;
            my @cr = split /\|/, $lr, -1;
            if ($cr[1] eq $id_consulta) {
                $linea_rec = join('|', $cr[0], $id_consulta, $id_paciente, $id_medico, $hoy_fecha, $folio_receta, $diag_receta, $r_json_clean);
                push @recetas_lineas, $linea_rec;
                $rec_encontrada = 1;
            } else {
                push @recetas_lineas, $lr;
            }
        }
        close $fhr;
    }
    push @recetas_lineas, $linea_rec unless $rec_encontrada;
    utils::db_manager::actualizar_archivo($recetas_file, $recetas_cabecera, \@recetas_lineas);
} else {
    # NO requiere receta o no contiene fármacos: purga preventiva absoluta para evitar fugas de otras consultas
    $payload{requiere_receta} = '0';
    $payload{medicamentos} = [];
    $payload{receta_json} = '[]';
    delete $payload{medicamentos_json};
    delete $payload{receta_folio};
    delete $payload{receta_indicaciones_extra};

    # Purgar cualquier receta residual asociada a este id_consulta en recetas.dat
    if (-e $recetas_file && open my $fhr, '<:encoding(UTF-8)', $recetas_file) {
        my @recetas_lineas = ();
        my $h = <$fhr>;
        $recetas_cabecera = $h ? $h : "$recetas_cabecera\n";
        chomp $recetas_cabecera;
        my $hubo_purga = 0;
        while (my $lr = <$fhr>) {
            chomp $lr;
            next if $lr =~ /^\s*$/;
            my @cr = split /\|/, $lr, -1;
            if ($cr[1] eq $id_consulta) {
                $hubo_purga = 1;
                next;
            }
            push @recetas_lineas, $lr;
        }
        close $fhr;
        if ($hubo_purga) {
            utils::db_manager::actualizar_archivo($recetas_file, $recetas_cabecera, \@recetas_lineas);
        }
    }
}

# --- 1.1 GESTIÓN Y AISLAMIENTO ESTRICTO DE CONSENTIMIENTO INFORMADO ---
my $requiere_consentimiento = $q->param('requiere_consentimiento') || $payload{requiere_consentimiento} || '0';
my $cons_file = resolver_tabla_por_paciente($id_paciente, $org_sess_priv, 'consentimientos.dat', auto_create => 1);
my $cons_cabecera = "id_consentimiento|id_consulta|id_paciente|id_medico|fecha|procedimiento|payload_json";

if ($requiere_consentimiento eq '1') {
    $payload{requiere_consentimiento} = '1';
    my $id_cons_vinculado = $q->param('id_consentimiento_vinculado') || $payload{id_consentimiento_vinculado} || '';
    $id_cons_vinculado =~ s/^\s+|\s+$//g;

    my $dir_cons_atom = File::Spec->catdir($FindBin::Bin, '..', 'dat', 'consentimientos');
    mkdir $dir_cons_atom unless -d $dir_cons_atom;
    my $file_cons_atom = File::Spec->catfile($dir_cons_atom, "paciente_${id_paciente}.json");

    if ($id_cons_vinculado ne '') {
        # Vincular el consentimiento real emitido en Paso 4 SIN crear un duplicado vacío
        $payload{id_consentimiento_vinculado} = $id_cons_vinculado;

        # 1) Asociar id_consulta en dat/consentimientos.dat
        if (-e $cons_file && open my $fhc, '<:encoding(UTF-8)', $cons_file) {
            my @cons_lineas = ();
            my $h = <$fhc>;
            $cons_cabecera = $h ? $h : "$cons_cabecera\n";
            chomp $cons_cabecera;
            my $hubo_act_dat = 0;
            while (my $lc = <$fhc>) {
                chomp $lc;
                next if $lc =~ /^\s*$/;
                my @cr = split /\|/, $lc, -1;
                if (($cr[0] // '') eq $id_cons_vinculado) {
                    $cr[1] = $id_consulta;
                    $lc = join('|', @cr);
                    $hubo_act_dat = 1;
                }
                push @cons_lineas, $lc;
            }
            close $fhc;
            utils::db_manager::actualizar_archivo($cons_file, $cons_cabecera, \@cons_lineas) if $hubo_act_dat;
        }

        # 2) Marcar como utilizado + id_consulta en dat/consentimientos/paciente_<id>.json
        if (-e $file_cons_atom && open(my $fh_vinc, '<:encoding(UTF-8)', $file_cons_atom)) {
            local $/;
            my $v_raw = <$fh_vinc>;
            close($fh_vinc);
            my $d_vinc = eval { decode_json($v_raw) };
            if ($d_vinc && ref($d_vinc->{consentimientos}) eq 'ARRAY') {
                my $hubo_act = 0;
                foreach my $it (@{ $d_vinc->{consentimientos} }) {
                    if (($it->{id_consentimiento} // '') eq $id_cons_vinculado) {
                        $it->{utilizado} = 1;
                        $it->{id_consulta} = $id_consulta;
                        $hubo_act = 1;
                        last;
                    }
                }
                if ($hubo_act && open(my $fh_vw, '>:encoding(UTF-8)', $file_cons_atom)) {
                    flock($fh_vw, LOCK_EX);
                    print $fh_vw encode_json($d_vinc);
                    flock($fh_vw, LOCK_UN);
                    close($fh_vw);
                }
            }
        }
    } elsif (($payload{procedimiento_descripcion} // '') =~ /\S/ || ($payload{firma_paciente_data} // '') =~ /\S/) {
        # Flujo directo legacy: solo crear nuevo registro si el usuario realmente capturó datos en el form principal
        unless (-d $firmas_dir) {
            mkdir $firmas_dir or warn "No se pudo crear directorio $firmas_dir: $!";
        }
        foreach my $tipo ('paciente', 'medico') {
            my $campo = "firma_${tipo}_data";
            my $b64_data = $q->param($campo) || $payload{$campo} || '';
            if ($b64_data =~ /^data:image\/(png|jpeg);base64,(.*)$/) {
                my ($ext, $base64) = ($1, $2);
                my $img_data = decode_base64($base64);
                my $filename = "${id_consentimiento_ref}_${tipo}.${ext}";
                my $filepath = File::Spec->catfile($firmas_dir, $filename);
                if (open my $fh_img, '>:raw', $filepath) {
                    print $fh_img $img_data;
                    close $fh_img;
                    $payload{$campo} = "uploads/firmas/$filename";
                    $payload{"tipo_firma_${tipo}"} = "Autógrafa Digital (Pad)";
                }
            }
        }

        my $proc_consentimiento = $payload{procedimiento_descripcion};
        my $consentimiento_json = encode_json(\%payload);
        $consentimiento_json =~ s/\r|\n/\\n/g;
        my $linea_cons = join('|', $id_consentimiento_ref, $id_consulta, $id_paciente, $id_medico, $hoy_fecha, $proc_consentimiento, $consentimiento_json);

        my @cons_lineas = ();
        my $cons_encontrado = 0;
        my $id_cons_final = $id_consentimiento_ref;
        if (-e $cons_file && open my $fhc, '<:encoding(UTF-8)', $cons_file) {
            my $h = <$fhc>;
            $cons_cabecera = $h ? $h : "$cons_cabecera\n";
            chomp $cons_cabecera;
            while (my $lc = <$fhc>) {
                chomp $lc;
                next if $lc =~ /^\s*$/;
                my @cr = split /\|/, $lc, -1;
                if (($cr[1] // '') eq $id_consulta) {
                    $id_cons_final = $cr[0];
                    $linea_cons = join('|', $cr[0], $id_consulta, $id_paciente, $id_medico, $hoy_fecha, $proc_consentimiento, $consentimiento_json);
                    push @cons_lineas, $linea_cons;
                    $cons_encontrado = 1;
                } else {
                    push @cons_lineas, $lc;
                }
            }
            close $fhc;
        }
        push @cons_lineas, $linea_cons unless $cons_encontrado;
        utils::db_manager::actualizar_archivo($cons_file, $cons_cabecera, \@cons_lineas);

        my @items_cons_atom = ();
        if (-e $file_cons_atom && open(my $fh_ja, '<:encoding(UTF-8)', $file_cons_atom)) {
            local $/;
            my $c_raw = <$fh_ja>;
            close($fh_ja);
            my $d_parsed = eval { decode_json($c_raw) };
            if ($d_parsed && ref($d_parsed->{consentimientos}) eq 'ARRAY') {
                @items_cons_atom = grep { ($_->{id_consulta} // '') ne $id_consulta } @{ $d_parsed->{consentimientos} };
            }
        }
        unshift @items_cons_atom, {
            id_consentimiento => $id_cons_final,
            id_consulta       => $id_consulta,
            id_paciente       => $id_paciente,
            id_medico         => $id_medico,
            tipo              => 'CONSULTA_PROCEDIMIENTO',
            ambito_uso        => 'USO_CONSULTA',
            utilizado         => 1,
            fecha             => $hoy_fecha,
            hora              => sprintf("%02d:%02d", $hour, $min),
            procedimiento     => $proc_consentimiento,
            objetivo          => $payload{procedimiento_objetivo} || '',
            beneficios        => $payload{procedimiento_beneficios} || '',
            riesgos           => $payload{procedimiento_riesgos} || '',
            alternativas      => $payload{procedimiento_alternativas} || '',
            firmas            => {
                paciente => $payload{firma_paciente_data} || '',
                medico   => $payload{firma_medico_data} || ''
            },
            estado            => 'Firmado'
        };
        if (open(my $fh_ja_w, '>:encoding(UTF-8)', $file_cons_atom)) {
            flock($fh_ja_w, LOCK_EX);
            print $fh_ja_w encode_json({ id_paciente => $id_paciente, actualizado => time(), consentimientos => \@items_cons_atom });
            flock($fh_ja_w, LOCK_UN);
            close($fh_ja_w);
        }
    } else {
        # Marcado sin consentimiento real vinculado ni datos capturados: evitar registro fantasma
        $payload{requiere_consentimiento} = '0';
    }
} else {
    # NO requiere consentimiento: purga preventiva absoluta para evitar fugas de otras consultas
    $payload{requiere_consentimiento} = '0';
    delete $payload{consentimiento_json};
    delete $payload{firma_paciente_data};
    delete $payload{firma_medico_data};
    delete $payload{tipo_firma_paciente};
    delete $payload{tipo_firma_medico};
    delete $payload{procedimiento_descripcion};
    delete $payload{procedimiento_objetivo};
    delete $payload{procedimiento_beneficios};
    delete $payload{procedimiento_riesgos};
    delete $payload{procedimiento_alternativas};

    # Purgar cualquier consentimiento previo asociado a este id_consulta en consentimientos.dat
    if (-e $cons_file && open my $fhc, '<:encoding(UTF-8)', $cons_file) {
        my @cons_lineas = ();
        my $h = <$fhc>;
        $cons_cabecera = $h ? $h : "$cons_cabecera\n";
        chomp $cons_cabecera;
        my $hubo_purga_cons = 0;
        while (my $lc = <$fhc>) {
            chomp $lc;
            next if $lc =~ /^\s*$/;
            my @cr = split /\|/, $lc, -1;
            if ($cr[1] eq $id_consulta) {
                $hubo_purga_cons = 1;
                next;
            }
            push @cons_lineas, $lc;
        }
        close $fhc;
        if ($hubo_purga_cons) {
            utils::db_manager::actualizar_archivo($cons_file, $cons_cabecera, \@cons_lineas);
        }
    }

    # Purgar también en repositorio atómico JSON si existía
    my $file_cons_atom = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'consentimientos', "paciente_${id_paciente}.json");
    if (-e $file_cons_atom && open(my $fh_ja, '<:encoding(UTF-8)', $file_cons_atom)) {
        local $/;
        my $c_raw = <$fh_ja>;
        close($fh_ja);
        my $d_parsed = eval { decode_json($c_raw) };
        if ($d_parsed && ref($d_parsed->{consentimientos}) eq 'ARRAY') {
            my @items_filtrados = grep { $_->{id_consulta} ne $id_consulta } @{ $d_parsed->{consentimientos} };
            if (scalar(@items_filtrados) != scalar(@{ $d_parsed->{consentimientos} })) {
                if (open(my $fh_ja_w, '>:encoding(UTF-8)', $file_cons_atom)) {
                    flock($fh_ja_w, LOCK_EX);
                    print $fh_ja_w encode_json({ id_paciente => $id_paciente, actualizado => time(), consentimientos => \@items_filtrados });
                    flock($fh_ja_w, LOCK_UN);
                    close($fh_ja_w);
                }
            }
        }
    }
}

# 1. Estructurar Contrato de Datos JSON SOAP Canónico (Regla de Oro #1) + Sello NOM-151
use Digest::SHA qw(sha256_hex);
my $eva_val = $payload{eva_dolor} || $payload{intensidad} || 1;
$payload{eva_dolor}  = $eva_val;
$payload{intensidad} = $eva_val;

my $es_nkda_val = $payload{es_nkda} || (($payload{alergias} // '') =~ /^(Sin alergias|NKDA|Negadas)$/i ? 1 : 0);
$payload{es_nkda} = $es_nkda_val;

my $pron_vida = $payload{pronostico_vida} || 'BUENO';
my $pron_func = $payload{pronostico_funcion} || 'BUENO';
$payload{pronostico_vida}    = $pron_vida;
$payload{pronostico_funcion} = $pron_func;

if (!$payload{hash_nom151}) {
    my $cad_nom = "||NOM-004|NOM-151|$id_consulta|$id_paciente|$id_medico|$hoy_fecha|$hoy_hora|" . ($payload{motivo} // '') . "|" . ($payload{impresion_clinica} // '') . "||";
    $payload{hash_nom151} = uc(sha256_hex(encode_utf8($cad_nom)));
}
$payload{estatus_clinico} ||= 'FIRMADA_NOM151';

my $esp_data_hash = {};
if ($payload{especialidad_data_json}) {
    eval { $esp_data_hash = decode_json(encode_utf8($payload{especialidad_data_json})); };
}
$esp_data_hash = {} unless ref($esp_data_hash) eq 'HASH';
$esp_data_hash->{odonto_estudios_seleccionados} = $payload{odonto_estudios_seleccionados} if $payload{odonto_estudios_seleccionados};
$esp_data_hash->{odonto_alias_seleccionado}     = $payload{odonto_alias_seleccionado} if $payload{odonto_alias_seleccionado};

$payload{soap} = {
    subjective => {
        motivo                  => $payload{motivo} // '',
        inicio_sintomas         => $payload{inicio_sintomas} // '',
        eva_dolor               => $eva_val,
        intensidad              => $eva_val,
        evolucion               => $payload{evolucion} // '',
        notas_patologicos       => $payload{antecedentes_patologicos} // '',
        notas_alergias          => $payload{alergias} // '',
        es_nkda                 => $es_nkda_val ? 1 : 0,
        requiere_consentimiento => $payload{requiere_consentimiento} // '0'
    },
    objective => {
        ta                           => $payload{ta} // '',
        fc                           => $payload{fc} // '',
        fr                           => $payload{fr} // '',
        temp                         => $payload{temp} // '',
        spo2                         => $payload{spo2} // '',
        glucosa                      => $payload{glucosa} // '',
        glucosa_tipo                 => $payload{glucosa_tipo} // 'AYUNO',
        peso                         => $payload{peso} // '',
        talla                        => $payload{talla} // '',
        imc                          => $payload{imc} // '',
        inspeccion_general           => $payload{inspeccion_general} // '',
        exploracion_cefalocaudal     => $payload{exploracion_cefalocaudal_json} // '{}',
        hallazgos_clinicos           => $payload{exploracion_hallazgos} // '',
        observaciones_estudios       => $payload{resultados_estudios} // '',
        pacs_estudios_seleccionados  => $payload{pacs_estudios_seleccionados} // '',
        practica_medica              => {
            inicio_ts                 => $payload{practica_inicio_ts} // '',
            fin_ts                    => $payload{practica_fin_ts} // '',
            duracion_seg              => int($payload{practica_duracion_seg} || 0),
            consentimiento_verificado => ($payload{practica_consentimiento_verificado} && $payload{practica_consentimiento_verificado} eq '1') ? 1 : 0,
            consentimiento_folio      => $payload{practica_consentimiento_folio} // ''
        },
        especialidad_data            => $esp_data_hash
    },
    assessment => {
        impresion_clinica         => $payload{impresion_clinica} // '',
        clave_diagnostico_cie10   => $payload{clave_diagnostico_cie10} // '',
        diagnostico_principal     => $payload{diagnostico_principal} // '',
        diagnosticos_secundarios  => $payload{diagnosticos_secundarios_json} // '[]',
        severidad                 => $payload{severidad} // 'Leve',
        pronostico_vida           => $pron_vida,
        pronostico_funcion        => $pron_func
    },
    plan => {
        plan_tratamiento          => $payload{plan_tratamiento} // '',
        indicaciones_higienico    => $payload{indicaciones_higienico} // '',
        datos_alarma              => $payload{datos_alarma} // '',
        ordenes_lab               => $payload{laboratorios_solicitados} // '',
        ordenes_gabinete          => $payload{gabinete_solicitados} // '',
        requiere_receta           => $payload{requiere_receta} // '0',
        receta_folio              => $payload{receta_folio} // '',
        medicamentos              => $payload{medicamentos} // []
    }
};

# Guardar la consulta
unless (-e $consultas_file) {
    open my $fh_new, '>:encoding(UTF-8)', $consultas_file;
    print $fh_new "id_consulta|id_paciente|id_cita|id_medico|timestamp|payload_json\n";
    close $fh_new;
}
my $json_str = JSON::PP->new->utf8(0)->encode(\%payload);
$json_str =~ s/\r|\n/\\n/g; # Escapar saltos de línea para mantener formato CSV
my $linea = join('|', $id_consulta, $id_paciente, $id_cita, $id_medico, time(), $json_str);

if (-e $consultas_file) {
    my @lines;
    my $cabecera = "";
    my $found = 0;
    if (open my $fh_c, '<:encoding(UTF-8)', $consultas_file) {
        my @all = <$fh_c>;
        close $fh_c;
        $cabecera = shift @all;
        chomp $cabecera if defined $cabecera;
        foreach my $l (@all) {
            chomp $l;
            my @c = split /\|/, $l, -1;
            if ($c[0] eq $id_consulta) {
                $l = $linea;
                $found = 1;
            }
            push @lines, $l;
        }
    }
    if (!$found) {
        push @lines, $linea;
    }
    utils::db_manager::actualizar_archivo($consultas_file, $cabecera, \@lines);
}

# 2. Sincronizar estado en citas.dat
my $citas_file = resolver_tabla_por_paciente($id_paciente, $org_sess_priv, 'citas.dat', auto_create => 1);

# Lógica de redondeo a bloques de 30 mins para evitar fracciones
my $min_start = ($min < 30) ? 0 : 30;
my $min_end   = ($min < 30) ? 30 : 0;
my $hour_start = $hour;
my $hour_end   = ($min < 30) ? $hour : $hour + 1;
$hour_end = 0 if $hour_end == 24;

my $hoy_hora_rounded = sprintf("%02d:%02d", $hour_start, $min_start);
my $hoy_hora_fin_rounded = sprintf("%02d:%02d", $hour_end, $min_end);

my $encontrada = 0;
if (-e $citas_file && open my $fh_in, '<:encoding(UTF-8)', $citas_file) {
    my @lineas = <$fh_in>;
    close $fh_in;
    
    my @nuevas_lineas;
    my $cabecera = shift @lineas;
    chomp $cabecera if defined $cabecera;
    
    foreach my $l (@lineas) {
        chomp $l;
        my @c = split /\|/, $l, -1;
        my $c0_clean = $c[0] // '';
        $c0_clean =~ s/^\s+|\s+$//g;
        my $c_id_pac = $c[2] // '';
        $c_id_pac =~ s/^\s+|\s+$//g;
        my $c_fec    = $c[3] // '';
        $c_fec =~ s/^\s+|\s+$//g;
        
        my $match = 0;
        if ($id_cita && $c0_clean eq $id_cita) {
            $match = 1;
        } elsif (!$id_cita && $c_id_pac eq $id_paciente && $c_fec eq $hoy_fecha && ($c[8]//'') !~ /^(Atendida|Cancelada)$/i) {
            $match = 1;
        }
        
        if ($match && !$encontrada) {
            $c[3] = $hoy_fecha; # Asegurar fecha de atención real en el cierre
            $c[8] = 'Atendida';
            $l = join('|', @c);
            $encontrada = 1;
        }
        push @nuevas_lineas, $l;
    }
    if ($encontrada) {
        utils::db_manager::actualizar_archivo($citas_file, $cabecera, \@nuevas_lineas);
    } elsif (!$id_cita) {
        # Si no había cita programada para hoy, registrar consulta express automática
        my $new_id_cita = "EXP-" . time() . "-" . int(rand(1000));
        my $linea = join('|', $new_id_cita, $id_medico, $id_paciente, $hoy_fecha, $hoy_hora_rounded, $hoy_hora_fin_rounded, 'Consulta Express Automática', 'Originada desde consultorio', 'Atendida', '');
        utils::db_manager::guardar_registro($citas_file, $linea);
    }
}

# 3. Flujo Clínico-Financiero Privado (Cotizaciones -> Tratamientos -> Caja -> Citas)
my $id_cotizacion = $q->param('id_cotizacion') || $payload{id_cotizacion} || '';
my $convertir_tratamiento = $q->param('convertir_tratamiento') || $payload{convertir_tratamiento} || '0';
my $id_tratamiento_param = $q->param('id_tratamiento') || $payload{id_tratamiento} || '';
my $caja_items_json = $q->param('caja_items_json') || $payload{caja_items_json} || '[]';
my $caja_monto_abono = (defined $q->param('caja_monto_abono') && $q->param('caja_monto_abono') ne '') 
    ? ($q->param('caja_monto_abono') + 0) 
    : ((defined $payload{caja_monto_abono} && $payload{caja_monto_abono} ne '') ? ($payload{caja_monto_abono} + 0) : 0);
my $caja_tipo_pago = $q->param('caja_tipo_pago') || $payload{caja_tipo_pago} || 'Liquidar';

my $id_neg = (defined $session_data->{id_empresa} && $session_data->{id_empresa} ne '') ? $session_data->{id_empresa} : '0';
my $id_suc = (defined $session_data->{id_sucursal} && $session_data->{id_sucursal} ne '') ? $session_data->{id_sucursal} : '0';

if (($id_neg eq '0' || $id_neg eq 'ORG-000') && defined $session_data->{usuario} && $session_data->{usuario} ne '') {
    my $usr_f = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'usuarios.dat');
    if (-e $usr_f && open my $fhu, '<:encoding(UTF-8)', $usr_f) {
        my $hdr = <$fhu>;
        while (my $l = <$fhu>) {
            chomp $l;
            my @f = split /!/, $l, -1;
            if ($f[0] eq $id_medico || (lc($f[2] // '') eq lc($session_data->{usuario}))) {
                my $raw_neg = $f[6] // '';
                my ($neg_id, $suc_id) = split /:/, $raw_neg;
                $id_neg = $neg_id if defined $neg_id && $neg_id ne '';
                $id_suc = $suc_id if defined $suc_id && $suc_id ne '';
                last;
            }
        }
        close $fhu;
    }
}
$id_neg ||= '0';
$id_suc ||= '0';

my $tipo_organizacion = 'Clínica';
my $archivo_config = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'negocios_config.dat');
if (-e $archivo_config && open my $fh_cfg, '<:encoding(UTF-8)', $archivo_config) {
    while (my $line = <$fh_cfg>) {
        $line =~ s/\R//g;
        next if $line =~ /^#|^\s*$/;
        my @f = split(/\|/, $line);
        if ($f[0] eq $id_neg && $f[1] eq 'TIPO_ORGANIZACION') {
            $tipo_organizacion = $f[2] // 'Clínica';
            last;
        }
    }
    close $fh_cfg;
}

my $org_clues = '';
my $org_nombre = '';
my $neg_file = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'negocios.dat');
if (-e $neg_file && open my $fhn, '<:encoding(UTF-8)', $neg_file) {
    my $hdr = <$fhn>;
    while (my $ln = <$fhn>) {
        chomp $ln;
        next if $ln =~ /^\s*$/;
        my @nr = split(/\|/, $ln, -1);
        if ($nr[0] eq $id_neg || ($id_neg eq '0' && $nr[0] eq '0')) {
            $org_nombre = $nr[1] // '';
            $org_clues  = $nr[18] // '';
            last;
        }
    }
    close $fhn;
}

if ($tipo_organizacion eq 'Clínica') {
    if (!$org_clues || $org_clues eq '0' || $org_nombre =~ /consultorio/i) {
        $tipo_organizacion = 'Consultorio Individual';
    }
}

my $es_consultorio = ($tipo_organizacion =~ /Consultorio/i) ? 1 : 0;

my $caja_items = [];
eval {
    $caja_items = decode_json(encode_utf8($caja_items_json)) if $caja_items_json;
};
my $tiene_cargos_directos = (ref($caja_items) eq 'ARRAY' && @$caja_items) ? 1 : 0;

# --- VALIDACIÓN Y DESCUENTO ATÓMICO DE STOCK DE PRODUCTOS EN CIERRE DE CONSULTA ---
my @alertas_stock_cierre;
if ($tiene_cargos_directos) {
    my $id_raiz_cat_c = catalogo_org_utils::resolver_id_raiz_catalogo($id_neg);
    my $rutas_cat_c   = catalogo_org_utils::obtener_rutas_catalogo($id_raiz_cat_c);
    my $archivo_prod_c = $rutas_cat_c->{productos} || '';

    my %demanda_prod_c;
    foreach my $it (@$caja_items) {
        my $raw_id = $it->{id} // '';
        my $id_pr  = $it->{id_prod} // '';
        if (!$id_pr && $raw_id =~ /^(?:PROD-|P-)(.+)$/) {
            $id_pr = $1;
        }
        if ($it->{is_producto} || $raw_id =~ /^(?:PROD-|P-)/ || $id_pr ne '') {
            $id_pr =~ s/^P-//;
            my $cant_req = int($it->{cantidad} || 1);
            $cant_req = 1 if $cant_req < 1;
            $demanda_prod_c{$id_pr} += $cant_req if $id_pr ne '';
        }
    }

    if (keys %demanda_prod_c && $archivo_prod_c && -e $archivo_prod_c) {
        if (open(my $fh_pr, '+<:encoding(UTF-8)', $archivo_prod_c)) {
            flock($fh_pr, LOCK_EX);
            my @raw_pr_lines = <$fh_pr>;
            my $pr_header = shift @raw_pr_lines // "id|nombre|precio|cantidad|presentacion|descripcion|stock_minimo\n";
            chomp $pr_header;
            $pr_header .= "|stock_minimo" unless $pr_header =~ /stock_minimo/i;

            my @nuevas_pr_lines;
            foreach my $pl (@raw_pr_lines) {
                chomp $pl;
                next if $pl =~ /^\s*$/;
                my @c = split(/\|/, $pl, -1);
                push @c, '5' while @c < 7;
                my $pid = $c[0] // '';

                if (exists $demanda_prod_c{$pid}) {
                    my $nom_p     = $c[1] || "Producto #$pid";
                    my $stock_act = int($c[3] || 0);
                    my $stock_min = (defined $c[6] && $c[6] ne '') ? int($c[6]) : 5;
                    my $req_q     = $demanda_prod_c{$pid};

                    if ($stock_act <= 0) {
                        close($fh_pr);
                        print encode_json({ ok => JSON::false, msg => "Cierre bloqueado: El producto '$nom_p' se encuentra agotado (Stock: 0)." });
                        exit;
                    }
                    if ($req_q > $stock_act) {
                        close($fh_pr);
                        print encode_json({ ok => JSON::false, msg => "Stock insuficiente para '$nom_p': solicitó $req_q unidad(es) y solo hay $stock_act disponible(s)." });
                        exit;
                    }

                    my $nuevo_stock = $stock_act - $req_q;
                    $c[3] = $nuevo_stock;

                    if ($nuevo_stock == 0) {
                        push @alertas_stock_cierre, "$nom_p se ha AGOTADO (0 u. restantes / Mínimo: $stock_min).";
                    } elsif ($nuevo_stock <= $stock_min) {
                        push @alertas_stock_cierre, "$nom_p alcanzó nivel de stock bajo ($nuevo_stock u. restantes / Mínimo: $stock_min).";
                    }
                }
                push @nuevas_pr_lines, join('|', @c[0..6]);
            }

            seek($fh_pr, 0, 0);
            truncate($fh_pr, 0);
            print $fh_pr "$pr_header\n";
            foreach my $nlp (@nuevas_pr_lines) {
                print $fh_pr "$nlp\n";
            }
            close($fh_pr);
        }
    }
}

my $caja_estado_tratamiento = $q->param('caja_estado_tratamiento') // $payload{caja_estado_tratamiento} // 'Cerrado';
my $es_cobro_recepcion = ($caja_estado_tratamiento =~ /Cobro/i) ? 1 : 0;
if ($es_cobro_recepcion) {
    $caja_monto_abono = 0; # El cobro se delega a recepción
}

# --- DETECCIÓN DE TRATAMIENTO ACTIVO Y ANTECEDENTES DE SALDO ---
my $cot_file  = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'cotizaciones.dat');
my $items_file = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'cotizaciones_items.dat');
my $trat_file = resolver_tabla_por_paciente($id_paciente, $org_sess_priv, 'tratamientos.dat', auto_create => 1);
my $fin_file  = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'estado_cuenta.dat');

my $tiene_tratamiento_activo = 0;
my $id_tratamiento_activo = '';
my $total_tratamiento_activo = 0;
if (-e $trat_file && open my $fh_tchk, '<:encoding(UTF-8)', $trat_file) {
    my $hdr = <$fh_tchk>;
    while (my $lt = <$fh_tchk>) {
        chomp $lt;
        next if $lt =~ /^\s*$/;
        my @tc = split /\|/, $lt, -1;
        if ($tc[1] eq $id_paciente && ($tc[3] // '') eq 'Abierto') {
            $tiene_tratamiento_activo = 1;
            $id_tratamiento_activo    = $tc[0];
            $total_tratamiento_activo = $tc[7] || 0;
            last;
        }
    }
    close $fh_tchk;
}

# Calcular saldo pendiente del paciente en estado_cuenta.dat
my $saldo_global_paciente = 0;
if (-e $fin_file && open my $fh_fbal, '<:encoding(UTF-8)', $fin_file) {
    <$fh_fbal>;
    my ($tot_cargos_p, $tot_abonos_p) = (0, 0);
    while (my $lf = <$fh_fbal>) {
        chomp $lf;
        next if $lf =~ /^\s*$/;
        my @fc = split /\|/, $lf, -1;
        if ($fc[2] eq $id_paciente) {
            if ($fc[3] eq 'Cargo') {
                $tot_cargos_p += ($fc[7] || 0);
            } elsif ($fc[3] eq 'Abono') {
                $tot_abonos_p += ($fc[7] || 0);
            }
        }
    }
    close $fh_fbal;
    $saldo_global_paciente = $tot_cargos_p - $tot_abonos_p;
    $saldo_global_paciente = 0 if $saldo_global_paciente < 0.005;
}

# Detección de continuidad de atención
my $motivo_in = $payload{motivo} || $q->param('motivo') || '';
my $es_motivo_continuacion = ($motivo_in =~ /continuaci[oó]n|seguimiento|control|revisi[oó]n|revaloraci[oó]n/i) ? 1 : 0;
my $es_consulta_continuacion = ($es_motivo_continuacion || ($tiene_tratamiento_activo && $saldo_global_paciente > 0)) ? 1 : 0;

# REGLA FINANCIERA: Si no hay cotización ni ítems directos explícitos enviados:
if (!$id_cotizacion && !$tiene_cargos_directos) {
    if ($es_consulta_continuacion) {
        # Es consulta de seguimiento/continuación: la consulta médica aplica tarifa $0.00
        $caja_items = [ { nombre => 'Consulta de Seguimiento / Continuación de Tratamiento', precio => 0.00, cantidad => 1 } ];
        $tiene_cargos_directos = 1;
    } else {
        # Primera vez sin cotización
        my $monto_cargo = $caja_monto_abono > 0 ? $caja_monto_abono : 500.00;
        $caja_items = [ { nombre => 'Consulta Médica', precio => $monto_cargo, cantidad => 1 } ];
        $tiene_cargos_directos = 1;
    }
}

my $total_cot = 0;
my $folio_str = '';
my $id_recibo = '';

# Si la consulta vinculó una cotización, marcarla inmediatamente como 'Convertida' para saldar el KPI
if ($id_cotizacion && $id_cotizacion ne 'ninguna') {
    if (-e $cot_file && open my $fh_c, '<:encoding(UTF-8)', $cot_file) {
        my @lineas = <$fh_c>;
        close $fh_c;
        
        my $cabecera = shift @lineas;
        chomp $cabecera if defined $cabecera;
        
        my @nuevas;
        foreach my $l (@lineas) {
            chomp $l;
            next if $l =~ /^\s*$/;
            my @c = split /\|/, $l, -1;
            if ($c[0] eq $id_cotizacion) {
                $total_cot = $c[3] // 0;
                $c[6] = 'Convertida';
                $l = join('|', @c);
            }
            push @nuevas, $l;
        }
        utils::db_manager::actualizar_archivo($cot_file, $cabecera, \@nuevas);
    }
}

if (($id_cotizacion && ($convertir_tratamiento eq '1' || $id_tratamiento_param)) || $tiene_cargos_directos || $caja_monto_abono > 0 || $tiene_tratamiento_activo) {
    my $fecha_fin = ($caja_estado_tratamiento eq 'Cerrado') ? $hoy_fecha : '';
    my $proxima_cita_id = $q->param('proxima_cita_id') // '';
    my $caja_metodo_pago = $q->param('caja_metodo_pago') // 'Efectivo';
    
    my $id_tratamiento = $id_tratamiento_param || ($tiene_tratamiento_activo ? $id_tratamiento_activo : '');
    my $es_tratamiento_existente = ($id_tratamiento && $tiene_tratamiento_activo) ? 1 : 0;
    
    # Calcular total de cargos directos de esta consulta
    my $total_cargos_directos = 0;
    foreach my $it (@$caja_items) {
        $total_cargos_directos += ($it->{precio} || 0) * ($it->{cantidad} || 1);
    }
    
    if ($id_tratamiento) {
        # A. ACTUALIZAR TRATAMIENTO EXISTENTE
        # Evaluar si el tratamiento queda liquidado con el abono o si el usuario eligió Cerrado / Liquidar
        my $saldo_restante_trat = $saldo_global_paciente - $caja_monto_abono;
        if ($saldo_restante_trat <= 0.005 || $caja_estado_tratamiento eq 'Cerrado' || $caja_tipo_pago eq 'Liquidar') {
            $caja_estado_tratamiento = 'Cerrado';
            $fecha_fin = $hoy_fecha;
        }

        if (-e $trat_file && open my $fh_t, '<:encoding(UTF-8)', $trat_file) {
            my @lineas = <$fh_t>;
            close $fh_t;
            
            my $cabecera = shift @lineas;
            chomp $cabecera if defined $cabecera;
            
            my @nuevas;
            foreach my $l (@lineas) {
                chomp $l;
                my @c = split /\|/, $l, -1;
                if ($c[0] eq $id_tratamiento) {
                    $c[3] = $caja_estado_tratamiento; # ESTADO
                    $c[5] = $fecha_fin;               # FECHA_FIN
                    $c[7] = ($c[7] || 0) + $total_cargos_directos; # TOTAL actualizado
                    $c[8] = $proxima_cita_id if $proxima_cita_id;  # ID_CITA
                    $l = join('|', @c);
                }
                push @nuevas, $l;
            }
            utils::db_manager::actualizar_archivo($trat_file, $cabecera, \@nuevas);
        }
    } else {
        # B. CREAR TRATAMIENTO NUEVO Y REGISTRAR CARGOS
        $id_tratamiento = 'TX-' . time() . '-' . int(rand(1000));
        
        # 2. Escribir fila en tratamientos.dat
        unless (-e $trat_file) {
            open my $fh_t, '>:encoding(UTF-8)', $trat_file;
            print $fh_t "ID_TRATAMIENTO|ID_PACIENTE|ID_COT|ESTADO|FECHA_INICIO|FECHA_FIN|ID_MEDICO|TOTAL|ID_CITA\n";
            close $fh_t;
        }
        
        my $total_trat = $total_cot + $total_cargos_directos;
        if ($caja_monto_abono >= $total_trat || $caja_tipo_pago eq 'Liquidar') {
            $caja_estado_tratamiento = 'Cerrado';
            $fecha_fin = $hoy_fecha;
        }
        my $linea_trat = join('|', 
            $id_tratamiento, $id_paciente, $id_cotizacion, $caja_estado_tratamiento, 
            $hoy_fecha, $fecha_fin, $id_medico, $total_trat, $proxima_cita_id
        );
        utils::db_manager::guardar_registro($trat_file, $linea_trat);
        
        # 3. Registrar cargos iniciales de la cotización desde cotizaciones_items.dat
        if ($id_cotizacion) {
            my @items_cot;
            if (-e $items_file && open my $fh_i, '<:encoding(UTF-8)', $items_file) {
                my $header = <$fh_i>;
                while (my $line = <$fh_i>) {
                    chomp $line;
                    my @c = split /\|/, $line, -1;
                    next unless @c >= 5;
                    if ($c[0] eq $id_cotizacion) {
                        push @items_cot, {
                            concepto => $c[1],
                            subtotal => $c[4] // 0
                        };
                    }
                }
                close $fh_i;
            }
            
            unless (-e $fin_file) {
                open my $fh_f, '>:encoding(UTF-8)', $fin_file;
                print $fh_f "ID_OS|ID_MOVIMIENTO|ID_PACIENTE|TIPO|CONCEPTO|MONTO_BASE|IVA|TOTAL|FECHA|ID_MEDICO|NOTAS|ALIAS\n";
                close $fh_f;
            }
            
            my $idx = 1;
            foreach my $it (@items_cot) {
                my $id_mov = 'MOV-' . time() . '-' . $idx++;
                my $nota_tratamiento = "Tratamiento: $id_tratamiento";
                $nota_tratamiento .= " | Cita #$id_cita" if $id_cita;
                $nota_tratamiento .= " | Consulta #$id_consulta";
                my $linea_cargo = join('|',
                    $id_tratamiento, $id_mov, $id_paciente, 'Cargo', $it->{concepto},
                    $it->{subtotal}, 0, $it->{subtotal}, $hoy_fecha, $id_medico,
                    $nota_tratamiento, ''
                );
                utils::db_manager::guardar_registro($fin_file, $linea_cargo);
            }
        }
    }
    
    # C. REGISTRAR CARGOS DIRECTOS (SI APLICA)
    if ($tiene_cargos_directos) {
        unless (-e $fin_file) {
            open my $fh_f, '>:encoding(UTF-8)', $fin_file;
            print $fh_f "ID_OS|ID_MOVIMIENTO|ID_PACIENTE|TIPO|CONCEPTO|MONTO_BASE|IVA|TOTAL|FECHA|ID_MEDICO|NOTAS|ALIAS\n";
            close $fh_f;
        }
        
        my $idx_dir = 100;
        foreach my $it (@$caja_items) {
            my $id_mov = 'MOV-' . time() . '-' . $idx_dir++;
            my $sub = ($it->{precio} || 0) * ($it->{cantidad} || 1);
            my $nota_cargo = "Tratamiento: $id_tratamiento | Cargo Directo";
            $nota_cargo .= " | Cita #$id_cita" if $id_cita;
            $nota_cargo .= " | Consulta #$id_consulta";
            my $linea_cargo = join('|',
                $id_tratamiento, $id_mov, $id_paciente, 'Cargo', $it->{nombre},
                $sub, 0, $sub, $hoy_fecha, $id_medico,
                $nota_cargo, ''
            );
            utils::db_manager::guardar_registro($fin_file, $linea_cargo);
        }
    }
    
    # D. REGISTRAR ABONO EN CAJA (PARA TODOS LOS CASOS)
    if ($caja_monto_abono > 0) {
        unless (-e $fin_file) {
            open my $fh_f, '>:encoding(UTF-8)', $fin_file;
            print $fh_f "ID_OS|ID_MOVIMIENTO|ID_PACIENTE|TIPO|CONCEPTO|MONTO_BASE|IVA|TOTAL|FECHA|ID_MEDICO|NOTAS|ALIAS\n";
            close $fh_f;
        }
        
        my $id_mov_abono = 'MOV-' . time() . '-ABONO';
        my $concepto_abono = "Abono en Caja - Metodo: $caja_metodo_pago";
        my $nota_abono = "Tratamiento: $id_tratamiento | Metodo: $caja_metodo_pago";
        $nota_abono .= " | Cita #$id_cita" if $id_cita;
        $nota_abono .= " | Consulta #$id_consulta";
        my $linea_abono = join('|',
            $id_tratamiento, $id_mov_abono, $id_paciente, 'Abono', $concepto_abono,
            $caja_monto_abono, 0, $caja_monto_abono, $hoy_fecha, $id_medico,
            $nota_abono, ''
        );
        utils::db_manager::guardar_registro($fin_file, $linea_abono);
    }
    
    # E. GENERAR RECIBO DE CAJA (FOLIOS CONSECUTIVOS POR SUCURSAL)
    if ($tiene_cargos_directos || $caja_monto_abono > 0) {
        my $id_raiz = catalogo_org_utils::resolver_id_raiz_catalogo($id_neg);
        my $next_folio = catalogo_org_utils::obtener_siguiente_folio_blindado($id_raiz, 0, $id_neg, $id_suc);
        $folio_str = $next_folio;
        $id_recibo = "RC-" . time() . "-" . int(rand(1000));
        my $elaborado_por = $session_data->{usuario} || $id_medico;
        
        my $recibos_file = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'folios_recibos_privados.dat');
        unless (-e $recibos_file) {
            open my $fh_r, '>:encoding(UTF-8)', $recibos_file;
            print $fh_r "ID_RECIBO|FOLIO|ID_NEGOCIO|ID_SUCURSAL|ID_CONSULTA|ID_PACIENTE|FECHA|HORA|TOTAL_CARGOS|TOTAL_ABONOS|METODO_PAGO|ELABORADO_POR|CONCEPTO|ITEMS_JSON|ESTATUS|ID_MEDICO|MOTIVO\n";
            close $fh_r;
        }
        
        # Preparar ítems estructurados para el recibo (ad-hoc para impresión)
        my @items_recibo;
        if (ref($caja_items) eq 'ARRAY' && @$caja_items) {
            foreach my $it (@$caja_items) {
                my $nom = $it->{nombre} || $it->{concepto} || 'Consulta y Servicios Médicos';
                my $cant = $it->{cantidad} || 1;
                my $pu = $it->{precio} || 0;
                my $sub = ($pu * $cant);
                push @items_recibo, {
                    concepto => $nom,
                    cantidad => int($cant),
                    precio   => sprintf('%.2f', $pu) + 0,
                    subtotal => sprintf('%.2f', $sub) + 0
                };
            }
        }
        if (!@items_recibo && $id_cotizacion && !$es_tratamiento_existente) {
            my $items_file = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'cotizaciones_items.dat');
            if (-e $items_file && open my $fh_ci, '<:encoding(UTF-8)', $items_file) {
                my $hdr = <$fh_ci>;
                while (my $l = <$fh_ci>) {
                    chomp $l;
                    my @c = split /\|/, $l, -1;
                    if ($c[0] eq $id_cotizacion) {
                        push @items_recibo, {
                            concepto => $c[1] || 'Servicio Médico',
                            cantidad => int($c[3] || 1),
                            precio   => sprintf('%.2f', $c[2] || 0) + 0,
                            subtotal => sprintf('%.2f', $c[4] || 0) + 0
                        };
                    }
                }
                close $fh_ci;
            }
        }

        # --- RESOLVER PROCEDENCIA DEL CONCEPTO DE CABECERA Y TRATAMIENTO ---
        my $odonto_sel_param = $q->param('odonto_estudios_seleccionados') || $payload{odonto_estudios_seleccionados} || '';
        my $odonto_alias_param = $q->param('odonto_alias_seleccionado') || $payload{odonto_alias_seleccionado} || '';
        
        my $nombre_cotizacion = '';
        if ($id_cotizacion && $id_cotizacion ne 'ninguna') {
            if (-e $cot_file && open my $fhc, '<:encoding(UTF-8)', $cot_file) {
                <$fhc>;
                while (my $lc = <$fhc>) {
                    chomp $lc;
                    my @cc = split /\|/, $lc, -1;
                    if ($cc[0] eq $id_cotizacion) {
                        $nombre_cotizacion = $cc[2] || '';
                        last;
                    }
                }
                close $fhc;
            }
        }
        
        # Resolver alias de odontograma si no viene explícito
        my $alias_odonto_resuelto = $odonto_alias_param;
        my $tiene_items_odonto = (grep { ($_->{id} // '') =~ /^OD-T-/ } @$caja_items) ? 1 : 0;
        
        if (!$alias_odonto_resuelto && ($odonto_sel_param || $tiene_items_odonto)) {
            my $target_od_id = (split /\s*,\s*/, $odonto_sel_param)[0] || '';
            my $json_od_file = File::Spec->catfile($FindBin::Bin, '..', 'dat', 'odontogramas', "paciente_${id_paciente}.json");
            if (-e $json_od_file && open my $fhj, '<:encoding(UTF-8)', $json_od_file) {
                local $/;
                my $cnt = <$fhj>;
                close $fhj;
                my $perf = eval { decode_json(encode_utf8($cnt)); };
                if ($perf && ref($perf->{odontogramas}) eq 'ARRAY') {
                    foreach my $od (@{ $perf->{odontogramas} }) {
                        if (!$target_od_id || $od->{id_odonto} eq $target_od_id) {
                            $alias_odonto_resuelto = $od->{alias} || '';
                            last;
                        }
                    }
                }
            }
            $alias_odonto_resuelto ||= 'Odontograma Clínico' if $tiene_items_odonto;
        }

        # Detección de especialidad Odontología
        my $espe_check_caja = $payload{especialidad} // $payload{espe_nombre_medico} // $session_data->{rol} // '';
        my $es_odonto_caja = ($espe_check_caja =~ /odontolog/i || ($payload{id_espe_medico} && $payload{id_espe_medico} eq '100') || $tiene_items_odonto || $alias_odonto_resuelto) ? 1 : 0;

        # Determinar si ya existen cargos con costo propios de la sesión
        my $tiene_cargos_con_costo = 0;
        foreach my $it (@items_recibo) {
            if (($it->{subtotal} || 0) > 0 && $it->{concepto} !~ /Abono|Liquidaci[oó]n/i) {
                $tiene_cargos_con_costo = 1;
                last;
            }
        }

        # DETERMINAR CONCEPTO GENERAL EN CABECERA (JERARQUÍA CANÓNICA DE PROCEDENCIAS):
        my $concepto_recibo = '';
        if ($id_cotizacion && $nombre_cotizacion) {
            # 1. Procedencia 1: Consulta con Cotización
            $concepto_recibo = $nombre_cotizacion;
        } elsif ($alias_odonto_resuelto || $tiene_items_odonto) {
            # 2. Procedencia 2: Consulta con Odontograma (sin cotización)
            $concepto_recibo = $alias_odonto_resuelto || 'Odontograma Clínico';
        } elsif ($es_consulta_continuacion && !$tiene_cargos_con_costo && $caja_monto_abono > 0) {
            # 4. Procedencia 4: Consulta de continuación / abono a tratamiento previo
            $concepto_recibo = ($saldo_global_paciente > 0 && $caja_monto_abono >= $saldo_global_paciente)
                ? "Liquidación de Tratamiento"
                : "Abono a Cuenta de Tratamiento";
        } else {
            # 3. Procedencia 3: Conceptos directos del Carrito (sin cotización ni odontograma)
            $concepto_recibo = $es_odonto_caja ? 'Consulta Odontológica' : 'Consulta Médica';
        }

        # REGLA ANTIMULTIPLICACIÓN DE ÍTEMS EN LA TABLA:
        # Solo inyectar la fila de Abono si la consulta NO tiene cargos clínicos con costo propios
        if (!$tiene_cargos_con_costo && $caja_monto_abono > 0) {
            # Descartar ítems informativos de $0.00 (como consulta de seguimiento a $0.00)
            @items_recibo = grep { ($_->{subtotal} || 0) > 0 } @items_recibo;
            
            my $concepto_abono_item = ($saldo_global_paciente > 0 && $caja_monto_abono >= $saldo_global_paciente)
                ? "Liquidación de Tratamiento" . ($saldo_global_paciente > 0 ? " (Saldo previo: \$$saldo_global_paciente)" : "")
                : "Abono a Cuenta de Tratamiento" . ($saldo_global_paciente > 0 ? " (Saldo previo: \$$saldo_global_paciente)" : "");
            
            push @items_recibo, {
                concepto => $concepto_abono_item,
                cantidad => 1,
                precio   => sprintf('%.2f', $caja_monto_abono) + 0,
                subtotal => sprintf('%.2f', $caja_monto_abono) + 0
            };
        }

        if (!@items_recibo) {
            my $monto_c = $total_cargos_directos > 0 ? $total_cargos_directos : ($caja_monto_abono > 0 ? $caja_monto_abono : 500);
            push @items_recibo, {
                concepto => ($es_odonto_caja ? 'Consulta Odontológica' : 'Consulta Médica General'),
                cantidad => 1,
                precio   => sprintf('%.2f', $monto_c) + 0,
                subtotal => sprintf('%.2f', $monto_c) + 0
            };
        }
        
        my $items_json_str = encode_json(\@items_recibo);

        # Base de cargos exigibles para el recibo:
        my $base_cargos_recibo = $total_cargos_directos;
        if ($total_cot > 0 && !$es_tratamiento_existente) {
            $base_cargos_recibo += $total_cot;
        } elsif (($es_tratamiento_existente || $es_consulta_continuacion) && $saldo_global_paciente > 0) {
            $base_cargos_recibo += $saldo_global_paciente;
        } elsif ($base_cargos_recibo == 0 && $caja_monto_abono > 0) {
            $base_cargos_recibo = $caja_monto_abono;
        }

        my $saldo_post_abono = $base_cargos_recibo - $caja_monto_abono;
        $saldo_post_abono = 0 if $saldo_post_abono < 0.005;
        my $estatus_recibo = ($saldo_post_abono <= 0.005 || $caja_estado_tratamiento eq 'Cerrado') ? 'Liquidado' : 'Cobrado';
        
        my $linea_recibo = join('|',
            $id_recibo, $folio_str, $id_neg, $id_suc, $id_consulta, $id_paciente, $hoy_fecha, $hoy_hora,
            $base_cargos_recibo, $caja_monto_abono, $caja_metodo_pago, $elaborado_por,
            $concepto_recibo, $items_json_str, $estatus_recibo, $id_medico, ''
        );
        utils::db_manager::guardar_registro($recibos_file, $linea_recibo);
    }
}

# 3.6 Finalizar Odontograma asignado si aplica (Especialidad Odontología)
my $odonto_sel = $q->param('odonto_estudios_seleccionados') || $payload{odonto_estudios_seleccionados} || '';
my $odonto_finalizar = $q->param('odonto_finalizar_al_cerrar') // $payload{odonto_finalizar_al_cerrar} // '0';
my $espe_check = $payload{especialidad} // $payload{espe_nombre_medico} // $session_data->{rol} // '';
my $es_odontologia = ($espe_check =~ /odontolog/i || ($payload{id_espe_medico} && $payload{id_espe_medico} eq '100')) ? 1 : 0;

if ($odonto_sel && ($odonto_finalizar eq '1' || $es_odontologia)) {
    my @target_odontos = split /\s*,\s*/, $odonto_sel;
    my %targets = map { $_ => 1 } grep { $_ ne '' } @target_odontos;
    
    if (keys %targets) {
        my $odonto_dir = File::Spec->catdir($FindBin::Bin, '..', 'dat', 'odontogramas');
        my $json_file  = File::Spec->catfile($odonto_dir, "paciente_${id_paciente}.json");
        my $dat_file   = resolver_tabla_por_paciente($id_paciente, $org_sess_priv, 'odontogramas.dat', auto_create => 1);
        
        my $modificado = 0;
        my $perfil = undef;
        
        if (-e $json_file && open my $fh_j, '<:encoding(UTF-8)', $json_file) {
            flock($fh_j, LOCK_SH);
            local $/;
            my $content = <$fh_j>;
            close $fh_j;
            eval { $perfil = decode_json(encode_utf8($content)); };
        }
        
        if ($perfil && ref($perfil->{odontogramas}) eq 'ARRAY') {
            foreach my $od (@{ $perfil->{odontogramas} }) {
                if ($targets{$od->{id_odonto}}) {
                    $od->{estado} = 'Finalizado';
                    $od->{fecha_finalizado} = sprintf("%04d-%02d-%02d %02d:%02d:%02d", $year+1900, $mon+1, $mday, $hour, $min, $sec);
                    $modificado = 1;
                }
            }
            if ($modificado) {
                if (open my $fh_jw, '>:encoding(UTF-8)', $json_file) {
                    flock($fh_jw, LOCK_EX);
                    print $fh_jw JSON->new->utf8(0)->pretty(1)->encode($perfil);
                    flock($fh_jw, LOCK_UN);
                    close $fh_jw;
                }
            }
        }
        
        # Sincronizar estado en dat/odontogramas.dat si existe
        if (-e $dat_file && open my $fh_d, '<:encoding(UTF-8)', $dat_file) {
            my @d_lines = <$fh_d>;
            close $fh_d;
            my $d_cab = shift @d_lines;
            chomp $d_cab if defined $d_cab;
            my @nuevas_d;
            my $d_mod = 0;
            foreach my $dl (@d_lines) {
                chomp $dl;
                my @dc = split /\|/, $dl, -1;
                if ($dc[0] eq $id_paciente && $targets{$dc[1]}) {
                    $dc[3] = ($dc[3] // '') . " [Finalizado en Consulta $id_consulta]";
                    $dl = join('|', @dc);
                    $d_mod = 1;
                }
                push @nuevas_d, $dl;
            }
            if ($d_mod) {
                utils::db_manager::actualizar_archivo($dat_file, $d_cab, \@nuevas_d);
            }
        }
    }
}

# 4. Limpiar borrador de autosave
my $draft_file = resolver_tabla_por_paciente($id_paciente, $org_sess_priv, 'consulta_draft.dat', auto_create => 1);
my $id_draft = "DRAFT-$id_paciente"; 
if (-e $draft_file) {
    if (open my $fh_d, '<:encoding(UTF-8)', $draft_file) {
        my @lineas = <$fh_d>;
        close $fh_d;
        
        my @nuevas;
        my $cab = shift @lineas;
        chomp $cab if defined $cab;
        
        foreach my $l (@lineas) {
            chomp $l;
            my @c = split /\|/, $l, -1;
            my $match_draft = ($c[0] eq $id_draft || ($c[1] && $c[1] eq $id_paciente) || ($id_cita && $c[2] && $c[2] eq $id_cita)) ? 1 : 0;
            push @nuevas, $l unless $match_draft;
        }
        utils::db_manager::actualizar_archivo($draft_file, $cab, \@nuevas);
    }
}

print encode_json({
    ok             => JSON::true,
    msg            => 'Consulta y transacciones de caja guardadas correctamente.',
    id_consulta    => $id_consulta,
    folio          => $folio_str,
    id_recibo      => $id_recibo,
    id_paciente    => $id_paciente,
    es_consultorio => $es_consultorio,
    recibo_script  => ($es_consultorio ? 'imprimir_recibo_caja_consultorio.pl' : 'imprimir_recibo_caja.pl'),
    alertas_stock  => \@alertas_stock_cierre
});
exit;
