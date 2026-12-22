# Reporte de Auditoría e Inconsistencias — Padrón Municipal (`QTSMP000116`)

**Última depuración ejecutada:** 2026-12-22 10:54  
**Organización:** `723800` (`CLINICA MEDICA DE ESPECIALIDADES JUAN PABLO II`)  
**Archivo normalizado (SSOT proyectado):** `dat/catalogos_CLUE/QTSMP000116/empleadosmun_QTSMP000116.dat`  
**Listado operativo para re-alta:** [empleados_inconsistentes_QTSMP000116.md](empleados_inconsistentes_QTSMP000116.md)

## Resumen Ejecutivo de la Depuración y Migración

| Métrica | Cantidad |
| :--- | ---: |
| Filas leídas del padrón fuente previo | 2192 |
| Registros inconsistentes / Baja removidos | 44 |
| Ramas familiares limpias migradas | 1135 |
| Total de registros limpios migrados | 2148 |
| Expedientes electrónicos nuevos creados | 2148 |
| Expedientes existentes enriquecidos | 0 |
| Registros históricos preservados en `Baja` por recibos previos | 17 |

## Desglose por Categoría de Inconsistencia

| Categoría | Cantidad |
| :--- | ---: |
| Columnas corruptas / delimitador roto | 28 |
| Duplicado entre ramas distintas | 5 |
| Duplicado intra-rama | 2 |
| Estatus Baja | 4 |
| Número de empleado inválido | 1 |
| Rama con múltiples Titulares | 2 |
| Rama sin Titular (cascada duplicado) | 1 |
| Rama sin Titular (huérfanos) | 1 |

## Detalle Completo de Líneas Removidas

| Línea | No. Empleado | Nombre | Relación | Categoría | Motivo |
| :---: | :---: | :--- | :---: | :--- | :--- |
| 125 | `504` | Villafuerte Franco María Del Rosario | Beneficiario | Columnas corruptas / delimitador roto | Estructura inválida (4 columnas; estatus='') |
| 126 | `504` | Escamilla Villafuerte Leonardo | Beneficiario | Columnas corruptas / delimitador roto | Estructura inválida (4 columnas; estatus='') |
| 127 | `504` | Escamilla Villafuerte Ximena | Beneficiario | Columnas corruptas / delimitador roto | Estructura inválida (4 columnas; estatus='') |
| 683 | `3453` | Bolaños Lira Marisol Anahí | Empleado | Columnas corruptas / delimitador roto | Estructura inválida (17 columnas; estatus='') |
| 690 | `3490` | Tenorio Pineda Elizabeth | Empleado | Columnas corruptas / delimitador roto | Estructura inválida (17 columnas; estatus='') |
| 798 | `3840` | Ibáñez Camacho Julieta Guillermina | Empleado | Columnas corruptas / delimitador roto | Estructura inválida (17 columnas; estatus='') |
| 799 | `3841` | Hernández Silva Blanca Gricelda | Empleado | Columnas corruptas / delimitador roto | Estructura inválida (17 columnas; estatus='') |
| 801 | `3843` | Silva Rivera Mireya | Empleado | Columnas corruptas / delimitador roto | Estructura inválida (17 columnas; estatus='') |
| 802 | `3843` | Franco Silva Dulce Guadalupe | Beneficiario | Columnas corruptas / delimitador roto | Estructura inválida (17 columnas; estatus='') |
| 803 | `3845` | Ramirez Lugo Venancio Pedro | Empleado | Columnas corruptas / delimitador roto | Estructura inválida (17 columnas; estatus='') |
| 806 | `3849` | Avila Basaldua Ma.Yessica | Empleado | Columnas corruptas / delimitador roto | Estructura inválida (17 columnas; estatus='') |
| 807 | `3852` | Lopez Velazquez Patricia | Empleado | Columnas corruptas / delimitador roto | Estructura inválida (17 columnas; estatus='') |
| 808 | `3852` | Martínez Díaz Joaquín Ernesto | Beneficiario | Columnas corruptas / delimitador roto | Estructura inválida (17 columnas; estatus='') |
| 820 | `3880` | Madera Cortes Hector Fernando | Empleado | Columnas corruptas / delimitador roto | Estructura inválida (17 columnas; estatus='') |
| 830 | `3978` | Lizarraga Navarrete Antonio | Empleado | Columnas corruptas / delimitador roto | Estructura inválida (17 columnas; estatus='') |
| 831 | `3978` | Salinas López Ana Itzel | Beneficiario | Columnas corruptas / delimitador roto | Estructura inválida (17 columnas; estatus='') |
| 832 | `3978` | Lizárraga Salinas Victoria | Beneficiario | Columnas corruptas / delimitador roto | Estructura inválida (17 columnas; estatus='') |
| 840 | `4035` | Olvera Servin Carolina | Empleado | Columnas corruptas / delimitador roto | Estructura inválida (17 columnas; estatus='') |
| 841 | `4035` | Olvera Servín Yaretzi | Beneficiario | Columnas corruptas / delimitador roto | Estructura inválida (17 columnas; estatus='') |
| 844 | `4045` | Arreola Morales Ramon | Empleado | Columnas corruptas / delimitador roto | Estructura inválida (17 columnas; estatus='') |
| 845 | `4045` | Olvera Olvera María Lilia | Beneficiario | Columnas corruptas / delimitador roto | Estructura inválida (17 columnas; estatus='') |
| 846 | `4045` | Arreola Olvera Leslie | Beneficiario | Columnas corruptas / delimitador roto | Estructura inválida (17 columnas; estatus='') |
| 1435 | `5962` | Rivera Pérez Nancy | Empleado | Columnas corruptas / delimitador roto | Estructura inválida (17 columnas; estatus='') |
| 1436 | `5962` | Ledesma Escamilla Eder Cristian | Beneficiario | Columnas corruptas / delimitador roto | Estructura inválida (17 columnas; estatus='') |
| 1437 | `5962` | Ledesma Rivera Matias | Beneficiario | Columnas corruptas / delimitador roto | Estructura inválida (17 columnas; estatus='') |
| 1438 | `5962` | Ledesma Rivera Cristopher Asaf | Beneficiario | Columnas corruptas / delimitador roto | Estructura inválida (17 columnas; estatus='') |
| 1439 | `5962` | Ledesma Rivera José Alberto | Beneficiario | Columnas corruptas / delimitador roto | Estructura inválida (17 columnas; estatus='') |
| 1440 | `5963` | Romero Osorio Humberto | Beneficiario | Columnas corruptas / delimitador roto | Estructura inválida (18 columnas; estatus='') |
| 1780 | `6637` | Gutierrez Rodriguez Enrique | Empleado | Estatus Baja | Registro con estatus 'Baja' excluido del padrón activo |
| 1781 | `6637` | Gutierrez Velazquez Maria Emilia | Beneficiario | Estatus Baja | Registro con estatus 'Baja' excluido del padrón activo |
| 1782 | `6637` | Velazquez Alcantara Olga | Beneficiario | Estatus Baja | Registro con estatus 'Baja' excluido del padrón activo |
| 1783 | `6637` | Gutierrez Velazquez Olga Celina | Beneficiario | Estatus Baja | Registro con estatus 'Baja' excluido del padrón activo |
| 2166 | `0000` | ISRAEL GONZALEZ HERNANDEZ | Empleado | Número de empleado inválido | Número de empleado '0000' no válido (vacío, ceros o caracteres ilegales) |
| 2083 | `7381` | Silis Garcia Daniela Alejandra | Beneficiario | Duplicado intra-rama | Persona repetida dentro de la misma rama #7381 |
| 2153 | `6061` | ALFREDO MEDINA RAMIREZ | Beneficiario | Duplicado intra-rama | Persona repetida dentro de la misma rama #6061 |
| 1026 | `4710` | David Rafael Herrra García | Empleado | Rama con múltiples Titulares | Rama #4710 tiene más de un registro con relación 'Empleado' |
| 1027 | `4710` | Alvarez Vega Jennifer | Empleado | Rama con múltiples Titulares | Rama #4710 tiene más de un registro con relación 'Empleado' |
| 2176 | `7308` | LOGAN ALEJANDRO ARREOLA ARTEAGA | Beneficiario | Rama sin Titular (huérfanos) | Rama #7308 no tiene registro activo con relación 'Empleado' |
| 1944 | `7046` | Marmolejo Miranda Fernando | Beneficiario | Duplicado entre ramas distintas | Mismo nombre ya registrado en rama #7489 (Empleado) |
| 1793 | `6652` | ANAYA MANDUJANO JESUS | Empleado | Duplicado entre ramas distintas | Mismo nombre ya registrado en rama #6552 (Empleado) |
| 1890 | `6883` | Barron Osornio Aidan Thiago | Beneficiario | Duplicado entre ramas distintas | Mismo nombre ya registrado en rama #2281 (Beneficiario) |
| 1889 | `6883` | Barron Osornio Alexa Aitana | Beneficiario | Duplicado entre ramas distintas | Mismo nombre ya registrado en rama #2281 (Beneficiario) |
| 1891 | `6883` | Barron Mendoza Adan | Beneficiario | Duplicado entre ramas distintas | Mismo nombre ya registrado en rama #2281 (Empleado) |
| 1794 | `6652` | Rivera Arteaga Juana | Beneficiario | Rama sin Titular (cascada duplicado) | Rama #6652 quedó sin titular tras depurar duplicado entre ramas |

## Respaldo Raw de Filas Removidas (Trazabilidad)

```text
[L125][Columnas corruptas / delimitador roto] 504!Villafuerte Franco María Del Rosario!Beneficiario!
[L126][Columnas corruptas / delimitador roto] 504!Escamilla Villafuerte Leonardo!Beneficiario!
[L127][Columnas corruptas / delimitador roto] 504!Escamilla Villafuerte Ximena!Beneficiario!
[L683][Columnas corruptas / delimitador roto] 3453!Bolaños Lira Marisol Anahí!Empleado!1!17!!!!!Activo!14/03/2026!12!!!!!
[L690][Columnas corruptas / delimitador roto] 3490!Tenorio Pineda Elizabeth!Empleado!1!17!!!!!Activo!14/03/2026!12!!!!!
[L798][Columnas corruptas / delimitador roto] 3840!Ibáñez Camacho Julieta Guillermina!Empleado!1!17!!!!!Activo!14/03/2026!12!!!!!
[L799][Columnas corruptas / delimitador roto] 3841!Hernández Silva Blanca Gricelda!Empleado!1!17!!!!!Activo!14/03/2026!12!!!!!
[L801][Columnas corruptas / delimitador roto] 3843!Silva Rivera Mireya!Empleado!1!17!!!!!Activo!14/03/2026!12!!!!!
[L802][Columnas corruptas / delimitador roto] 3843!Franco Silva Dulce Guadalupe!Beneficiario!1!17!!!!!Activo!14/03/2026!12!!!!!
[L803][Columnas corruptas / delimitador roto] 3845!Ramirez Lugo Venancio Pedro!Empleado!1!17!!!!!Activo!14/03/2026!12!!!!!
[L806][Columnas corruptas / delimitador roto] 3849!Avila Basaldua Ma.Yessica!Empleado!1!17!!!!!Activo!14/03/2026!12!!!!!
[L807][Columnas corruptas / delimitador roto] 3852!Lopez Velazquez Patricia!Empleado!1!17!!!!!Activo!14/03/2026!12!!!!!
[L808][Columnas corruptas / delimitador roto] 3852!Martínez Díaz Joaquín Ernesto!Beneficiario!1!17!!!!!Activo!14/03/2026!12!!!!!
[L820][Columnas corruptas / delimitador roto] 3880!Madera Cortes Hector Fernando!Empleado!1!17!!!!!Activo!14/03/2026!12!!!!!
[L830][Columnas corruptas / delimitador roto] 3978!Lizarraga Navarrete Antonio!Empleado!1!17!!!!!Activo!14/03/2026!12!!!!!
[L831][Columnas corruptas / delimitador roto] 3978!Salinas López Ana Itzel!Beneficiario!1!17!!!!!Activo!14/03/2026!12!!!!!
[L832][Columnas corruptas / delimitador roto] 3978!Lizárraga Salinas Victoria!Beneficiario!1!17!!!!!Activo!14/03/2026!12!!!!!
[L840][Columnas corruptas / delimitador roto] 4035!Olvera Servin Carolina!Empleado!1!17!!!!!Activo!14/03/2026!12!!!!!
[L841][Columnas corruptas / delimitador roto] 4035!Olvera Servín Yaretzi!Beneficiario!1!17!!!!!Activo!14/03/2026!12!!!!!
[L844][Columnas corruptas / delimitador roto] 4045!Arreola Morales Ramon!Empleado!1!17!!!!!Activo!14/03/2026!12!!!!!
[L845][Columnas corruptas / delimitador roto] 4045!Olvera Olvera María Lilia!Beneficiario!1!17!!!!!Activo!14/03/2026!12!!!!!
[L846][Columnas corruptas / delimitador roto] 4045!Arreola Olvera Leslie!Beneficiario!1!17!!!!!Activo!14/03/2026!12!!!!!
[L1435][Columnas corruptas / delimitador roto] 5962!Rivera Pérez Nancy!Empleado!1!17!!!!!Activo!14/03/2026!12!!!!!
[L1436][Columnas corruptas / delimitador roto] 5962!Ledesma Escamilla Eder Cristian!Beneficiario!1!17!0000000000!!!!Activo!14/03/2026!12!!!!!
[L1437][Columnas corruptas / delimitador roto] 5962!Ledesma Rivera Matias!Beneficiario!1!17!0000000000!!!!Activo!14/03/2026!12!!!!!
[L1438][Columnas corruptas / delimitador roto] 5962!Ledesma Rivera Cristopher Asaf!Beneficiario!1!17!0000000000!!!!Activo!14/03/2026!12!!!!!
[L1439][Columnas corruptas / delimitador roto] 5962!Ledesma Rivera José Alberto!Beneficiario!1!17!0000000000!!!!Activo!14/03/2026!12!!!!!
[L1440][Columnas corruptas / delimitador roto] 5963!Romero Osorio Humberto!Beneficiario!1!17!0000000000!!!!!Activo!14/03/2026!12!!!!!
[L1780][Estatus Baja] 6637!Gutierrez Rodriguez Enrique!Empleado!1!17!4422498739!!Baja!02/10/2025!12!Andrea González Hernández!21/10/2026!!!
[L1781][Estatus Baja] 6637!Gutierrez Velazquez Maria Emilia!Beneficiario!1!17!4422498739!!Baja!02/10/2025!12!Andrea González Hernández!21/10/2026!!!
[L1782][Estatus Baja] 6637!Velazquez Alcantara Olga!Beneficiario!1!17!4422191227!!Baja!02/10/2025!12!Andrea González Hernández!21/10/2026!!!
[L1783][Estatus Baja] 6637!Gutierrez Velazquez Olga Celina!Beneficiario!1!17!4422191227!!Baja!02/10/2025!12!Andrea González Hernández!21/10/2026!!!
[L2166][Número de empleado inválido] 0000!ISRAEL GONZALEZ HERNANDEZ !Empleado!1!17!000000000!!Activo!09/11/2026!Jared Manuel Castro!!!!
[L2083][Duplicado intra-rama] 7381!Silis Garcia Daniela Alejandra!Beneficiario!1!17!4423392024!!Activo!03/01/2026!12!!!!!
[L2153][Duplicado intra-rama] 6061!ALFREDO MEDINA RAMIREZ!Beneficiario!1!2!000000000!!Activo!27/10/2026!Jared Manuel Castro!!!!
[L1026][Rama con múltiples Titulares] 4710!David Rafael Herrra García!Empleado!1!17!0000000000!!Activo!!!8!14/03/2026!!!
[L1027][Rama con múltiples Titulares] 4710!Alvarez Vega Jennifer!Empleado!1!17!0000000000!!Activo!!!8!14/03/2026!!!
[L2176][Rama sin Titular (huérfanos)] 7308!LOGAN ALEJANDRO ARREOLA ARTEAGA !Beneficiario!1!3!4425698752!!Activo!18/11/2026!Jared Manuel Castro!!!!
[L1944][Duplicado entre ramas distintas] 7046!Marmolejo Miranda Fernando!Beneficiario!1!7!4425793536!!Activo!03/01/2026!10!!!!!
[L1793][Duplicado entre ramas distintas] 6652!ANAYA MANDUJANO JESUS!Empleado!1!2!5555555555!!Activo!04/12/2025!8!8!04/12/2025!!!
[L1890][Duplicado entre ramas distintas] 6883!Barron Osornio Aidan Thiago!Beneficiario!1!17!4424947768!!Activo!20/10/2025!12!!!!!
[L1889][Duplicado entre ramas distintas] 6883!Barron Osornio Alexa Aitana!Beneficiario!1!17!4424947768!!Activo!29/09/2025!10!!!!!
[L1891][Duplicado entre ramas distintas] 6883!Barron Mendoza Adan!Beneficiario!1!17!4428383148!!Activo!06/02/2026!6!!!!!
[L1794][Rama sin Titular (cascada duplicado)] 6652!Rivera Arteaga Juana!Beneficiario!1!2!4427386966!!Activo!24/02/2026!12!!!!!
```
