# Registro de Inconsistencias y Bajas — Padrón Municipal (`empleadosmun_QTSMP000116.dat`)

> [!IMPORTANT]
> Los registros listados en este documento fueron **removidos temporalmente** de [empleadosmun_QTSMP000116.dat](file:///c:/xampp/htdocs/ospulso/dat/catalogos_CLUE/QTSMP000116/empleadosmun_QTSMP000116.dat) para su revisión administrativa. Una vez validado su estatus o corregida su estructura, deberán volver a darse de alta correctamente desde el módulo de Empleados Municipales.

## Resumen Ejecutivo de Depuración

| Métrica | Cantidad |
| :--- | ---: |
| Registros originales auditados | **2179** |
| Registros removidos por inconsistencia / Baja | **48** |
| Registros vigentes en padrón limpio | **2131** |
| Ramas familiares (empleados únicos) vigentes | **1126** |

### Desglose por Tipo de Inconsistencia

| Categoría | Registros |
| :--- | ---: |
| 1. Registros con Estatus BAJA | 4 |
| 2. Número de Empleado Inválido | 1 |
| 3. Líneas con Estructura Corrupta o Columnas Desplazadas | 28 |
| 4. Ramas sin Titular (Solo Beneficiario) | 1 |
| 5. Ramas con Múltiples Titulares (Empleado > 1) | 4 |
| 6. Registros Duplicados Dentro de la Misma Rama | 2 |
| 7. Duplicados Entre Distintas Ramas | 7 |
| 8. Nombres con Caracteres No Alfabéticos | 1 |

---

## 1. Registros con Estatus BAJA (4)

| Línea Orig. | No. Emp | Nombre Completo | Relación | Dep. | Teléfono | Estatus | Motivo |
| :---: | :---: | :--- | :---: | :--- | :---: | :---: | :--- |
| L1780 | `6637` | Gutierrez Rodriguez Enrique | Empleado | 17 (DIF) | 4422498739 | Baja | Estatus administrativo 'Baja' en padrón fuente. |
| L1781 | `6637` | Gutierrez Velazquez Maria Emilia | Beneficiario | 17 (DIF) | 4422498739 | Baja | Estatus administrativo 'Baja' en padrón fuente. |
| L1782 | `6637` | Velazquez Alcantara Olga | Beneficiario | 17 (DIF) | 4422191227 | Baja | Estatus administrativo 'Baja' en padrón fuente. |
| L1783 | `6637` | Gutierrez Velazquez Olga Celina | Beneficiario | 17 (DIF) | 4422191227 | Baja | Estatus administrativo 'Baja' en padrón fuente. |

<details>
<summary>Ver líneas originales exactas (respaldo crudo para re-alta)</summary>

```text
L1780: 6637!Gutierrez Rodriguez Enrique!Empleado!1!17!4422498739!!Baja!02/10/2025!12!Andrea González Hernández!21/10/2026!!!
L1781: 6637!Gutierrez Velazquez Maria Emilia!Beneficiario!1!17!4422498739!!Baja!02/10/2025!12!Andrea González Hernández!21/10/2026!!!
L1782: 6637!Velazquez Alcantara Olga!Beneficiario!1!17!4422191227!!Baja!02/10/2025!12!Andrea González Hernández!21/10/2026!!!
L1783: 6637!Gutierrez Velazquez Olga Celina!Beneficiario!1!17!4422191227!!Baja!02/10/2025!12!Andrea González Hernández!21/10/2026!!!
```
</details>

## 2. Número de Empleado Inválido (1)

| Línea Orig. | No. Emp | Nombre Completo | Relación | Dep. | Teléfono | Estatus | Motivo |
| :---: | :---: | :--- | :---: | :--- | :---: | :---: | :--- |
| L2166 | `0000` | ISRAEL GONZALEZ HERNANDEZ  | Empleado | 17 (DIF) | 000000000 | Activo | Número de empleado inválido ('0000'). |

<details>
<summary>Ver líneas originales exactas (respaldo crudo para re-alta)</summary>

```text
L2166: 0000!ISRAEL GONZALEZ HERNANDEZ !Empleado!1!17!000000000!!Activo!09/11/2026!Jared Manuel Castro!!!!
```
</details>

## 3. Líneas con Estructura Corrupta o Columnas Desplazadas (28)

| Línea Orig. | No. Emp | Nombre Completo | Relación | Dep. | Teléfono | Estatus | Motivo |
| :---: | :---: | :--- | :---: | :--- | :---: | :---: | :--- |
| L125 | `504` | Villafuerte Franco María Del Rosario | Beneficiario | — | — | (vacío) | Línea truncada (4 columnas; faltan dependencia, teléfono y estatus). |
| L126 | `504` | Escamilla Villafuerte Leonardo | Beneficiario | — | — | (vacío) | Línea truncada (4 columnas; faltan dependencia, teléfono y estatus). |
| L127 | `504` | Escamilla Villafuerte Ximena | Beneficiario | — | — | (vacío) | Línea truncada (4 columnas; faltan dependencia, teléfono y estatus). |
| L683 | `3453` | Bolaños Lira Marisol Anahí | Empleado | 17 (DIF) | — | (vacío) | Columnas desplazadas por delimitadores '!' extra (17 columnas; estatus desplazado fuera de columna 8). |
| L690 | `3490` | Tenorio Pineda Elizabeth | Empleado | 17 (DIF) | — | (vacío) | Columnas desplazadas por delimitadores '!' extra (17 columnas; estatus desplazado fuera de columna 8). |
| L798 | `3840` | Ibáñez Camacho Julieta Guillermina | Empleado | 17 (DIF) | — | (vacío) | Columnas desplazadas por delimitadores '!' extra (17 columnas; estatus desplazado fuera de columna 8). |
| L799 | `3841` | Hernández Silva Blanca Gricelda | Empleado | 17 (DIF) | — | (vacío) | Columnas desplazadas por delimitadores '!' extra (17 columnas; estatus desplazado fuera de columna 8). |
| L801 | `3843` | Silva Rivera Mireya | Empleado | 17 (DIF) | — | (vacío) | Columnas desplazadas por delimitadores '!' extra (17 columnas; estatus desplazado fuera de columna 8). |
| L802 | `3843` | Franco Silva Dulce Guadalupe | Beneficiario | 17 (DIF) | — | (vacío) | Columnas desplazadas por delimitadores '!' extra (17 columnas; estatus desplazado fuera de columna 8). |
| L803 | `3845` | Ramirez Lugo Venancio Pedro | Empleado | 17 (DIF) | — | (vacío) | Columnas desplazadas por delimitadores '!' extra (17 columnas; estatus desplazado fuera de columna 8). |
| L806 | `3849` | Avila Basaldua Ma.Yessica | Empleado | 17 (DIF) | — | (vacío) | Columnas desplazadas por delimitadores '!' extra (17 columnas; estatus desplazado fuera de columna 8). |
| L807 | `3852` | Lopez Velazquez Patricia | Empleado | 17 (DIF) | — | (vacío) | Columnas desplazadas por delimitadores '!' extra (17 columnas; estatus desplazado fuera de columna 8). |
| L808 | `3852` | Martínez Díaz Joaquín Ernesto | Beneficiario | 17 (DIF) | — | (vacío) | Columnas desplazadas por delimitadores '!' extra (17 columnas; estatus desplazado fuera de columna 8). |
| L820 | `3880` | Madera Cortes Hector Fernando | Empleado | 17 (DIF) | — | (vacío) | Columnas desplazadas por delimitadores '!' extra (17 columnas; estatus desplazado fuera de columna 8). |
| L830 | `3978` | Lizarraga Navarrete Antonio | Empleado | 17 (DIF) | — | (vacío) | Columnas desplazadas por delimitadores '!' extra (17 columnas; estatus desplazado fuera de columna 8). |
| L831 | `3978` | Salinas López Ana Itzel | Beneficiario | 17 (DIF) | — | (vacío) | Columnas desplazadas por delimitadores '!' extra (17 columnas; estatus desplazado fuera de columna 8). |
| L832 | `3978` | Lizárraga Salinas Victoria | Beneficiario | 17 (DIF) | — | (vacío) | Columnas desplazadas por delimitadores '!' extra (17 columnas; estatus desplazado fuera de columna 8). |
| L840 | `4035` | Olvera Servin Carolina | Empleado | 17 (DIF) | — | (vacío) | Columnas desplazadas por delimitadores '!' extra (17 columnas; estatus desplazado fuera de columna 8). |
| L841 | `4035` | Olvera Servín Yaretzi | Beneficiario | 17 (DIF) | — | (vacío) | Columnas desplazadas por delimitadores '!' extra (17 columnas; estatus desplazado fuera de columna 8). |
| L844 | `4045` | Arreola Morales Ramon | Empleado | 17 (DIF) | — | (vacío) | Columnas desplazadas por delimitadores '!' extra (17 columnas; estatus desplazado fuera de columna 8). |
| L845 | `4045` | Olvera Olvera María Lilia | Beneficiario | 17 (DIF) | — | (vacío) | Columnas desplazadas por delimitadores '!' extra (17 columnas; estatus desplazado fuera de columna 8). |
| L846 | `4045` | Arreola Olvera Leslie | Beneficiario | 17 (DIF) | — | (vacío) | Columnas desplazadas por delimitadores '!' extra (17 columnas; estatus desplazado fuera de columna 8). |
| L1435 | `5962` | Rivera Pérez Nancy | Empleado | 17 (DIF) | — | (vacío) | Columnas desplazadas por delimitadores '!' extra (17 columnas; estatus desplazado fuera de columna 8). |
| L1436 | `5962` | Ledesma Escamilla Eder Cristian | Beneficiario | 17 (DIF) | 0000000000 | (vacío) | Columnas desplazadas por delimitadores '!' extra (17 columnas; estatus desplazado fuera de columna 8). |
| L1437 | `5962` | Ledesma Rivera Matias | Beneficiario | 17 (DIF) | 0000000000 | (vacío) | Columnas desplazadas por delimitadores '!' extra (17 columnas; estatus desplazado fuera de columna 8). |
| L1438 | `5962` | Ledesma Rivera Cristopher Asaf | Beneficiario | 17 (DIF) | 0000000000 | (vacío) | Columnas desplazadas por delimitadores '!' extra (17 columnas; estatus desplazado fuera de columna 8). |
| L1439 | `5962` | Ledesma Rivera José Alberto | Beneficiario | 17 (DIF) | 0000000000 | (vacío) | Columnas desplazadas por delimitadores '!' extra (17 columnas; estatus desplazado fuera de columna 8). |
| L1440 | `5963` | Romero Osorio Humberto | Beneficiario | 17 (DIF) | 0000000000 | (vacío) | Columnas desplazadas por delimitadores '!' extra (18 columnas; estatus desplazado fuera de columna 8). |

<details>
<summary>Ver líneas originales exactas (respaldo crudo para re-alta)</summary>

```text
L125: 504!Villafuerte Franco María Del Rosario!Beneficiario!
L126: 504!Escamilla Villafuerte Leonardo!Beneficiario!
L127: 504!Escamilla Villafuerte Ximena!Beneficiario!
L683: 3453!Bolaños Lira Marisol Anahí!Empleado!1!17!!!!!Activo!14/03/2026!12!!!!!
L690: 3490!Tenorio Pineda Elizabeth!Empleado!1!17!!!!!Activo!14/03/2026!12!!!!!
L798: 3840!Ibáñez Camacho Julieta Guillermina!Empleado!1!17!!!!!Activo!14/03/2026!12!!!!!
L799: 3841!Hernández Silva Blanca Gricelda!Empleado!1!17!!!!!Activo!14/03/2026!12!!!!!
L801: 3843!Silva Rivera Mireya!Empleado!1!17!!!!!Activo!14/03/2026!12!!!!!
L802: 3843!Franco Silva Dulce Guadalupe!Beneficiario!1!17!!!!!Activo!14/03/2026!12!!!!!
L803: 3845!Ramirez Lugo Venancio Pedro!Empleado!1!17!!!!!Activo!14/03/2026!12!!!!!
L806: 3849!Avila Basaldua Ma.Yessica!Empleado!1!17!!!!!Activo!14/03/2026!12!!!!!
L807: 3852!Lopez Velazquez Patricia!Empleado!1!17!!!!!Activo!14/03/2026!12!!!!!
L808: 3852!Martínez Díaz Joaquín Ernesto!Beneficiario!1!17!!!!!Activo!14/03/2026!12!!!!!
L820: 3880!Madera Cortes Hector Fernando!Empleado!1!17!!!!!Activo!14/03/2026!12!!!!!
L830: 3978!Lizarraga Navarrete Antonio!Empleado!1!17!!!!!Activo!14/03/2026!12!!!!!
L831: 3978!Salinas López Ana Itzel!Beneficiario!1!17!!!!!Activo!14/03/2026!12!!!!!
L832: 3978!Lizárraga Salinas Victoria!Beneficiario!1!17!!!!!Activo!14/03/2026!12!!!!!
L840: 4035!Olvera Servin Carolina!Empleado!1!17!!!!!Activo!14/03/2026!12!!!!!
L841: 4035!Olvera Servín Yaretzi!Beneficiario!1!17!!!!!Activo!14/03/2026!12!!!!!
L844: 4045!Arreola Morales Ramon!Empleado!1!17!!!!!Activo!14/03/2026!12!!!!!
L845: 4045!Olvera Olvera María Lilia!Beneficiario!1!17!!!!!Activo!14/03/2026!12!!!!!
L846: 4045!Arreola Olvera Leslie!Beneficiario!1!17!!!!!Activo!14/03/2026!12!!!!!
L1435: 5962!Rivera Pérez Nancy!Empleado!1!17!!!!!Activo!14/03/2026!12!!!!!
L1436: 5962!Ledesma Escamilla Eder Cristian!Beneficiario!1!17!0000000000!!!!Activo!14/03/2026!12!!!!!
L1437: 5962!Ledesma Rivera Matias!Beneficiario!1!17!0000000000!!!!Activo!14/03/2026!12!!!!!
L1438: 5962!Ledesma Rivera Cristopher Asaf!Beneficiario!1!17!0000000000!!!!Activo!14/03/2026!12!!!!!
L1439: 5962!Ledesma Rivera José Alberto!Beneficiario!1!17!0000000000!!!!Activo!14/03/2026!12!!!!!
L1440: 5963!Romero Osorio Humberto!Beneficiario!1!17!0000000000!!!!!Activo!14/03/2026!12!!!!!
```
</details>

## 4. Ramas sin Titular (Solo Beneficiario) (1)

| Línea Orig. | No. Emp | Nombre Completo | Relación | Dep. | Teléfono | Estatus | Motivo |
| :---: | :---: | :--- | :---: | :--- | :---: | :---: | :--- |
| L2176 | `7308` | LOGAN ALEJANDRO ARREOLA ARTEAGA  | Beneficiario | 3 (ADMINISTRACION / RECURSOS HUMANOS) | 4425698752 | Activo | El número de empleado #7308 no cuenta con registro Titular (Empleado). |

<details>
<summary>Ver líneas originales exactas (respaldo crudo para re-alta)</summary>

```text
L2176: 7308!LOGAN ALEJANDRO ARREOLA ARTEAGA !Beneficiario!1!3!4425698752!!Activo!18/11/2026!Jared Manuel Castro!!!!
```
</details>

## 5. Ramas con Múltiples Titulares (Empleado > 1) (4)

| Línea Orig. | No. Emp | Nombre Completo | Relación | Dep. | Teléfono | Estatus | Motivo |
| :---: | :---: | :--- | :---: | :--- | :---: | :---: | :--- |
| L1025 | `4710` | Vega Hernandez Ana Laura | Empleado | 17 (DIF) | 4425652671 | Activo | La rama #4710 registra 3 filas con relación 'Empleado'; requiere definir único titular. |
| L1026 | `4710` | David Rafael Herrra García | Empleado | 17 (DIF) | 0000000000 | Activo | La rama #4710 registra 3 filas con relación 'Empleado'; requiere definir único titular. |
| L1027 | `4710` | Alvarez Vega Jennifer | Empleado | 17 (DIF) | 0000000000 | Activo | La rama #4710 registra 3 filas con relación 'Empleado'; requiere definir único titular. |
| L1028 | `4710` | Herrera Vega Iker Khaled | Beneficiario | 17 (DIF) | 4425652671 | Activo | La rama #4710 registra 3 filas con relación 'Empleado'; requiere definir único titular. |

<details>
<summary>Ver líneas originales exactas (respaldo crudo para re-alta)</summary>

```text
L1025: 4710!Vega Hernandez Ana Laura!Empleado!1!17!4425652671!!Activo!25/11/2025!12!8!26/05/2026!!!
L1026: 4710!David Rafael Herrra García!Empleado!1!17!0000000000!!Activo!!!8!14/03/2026!!!
L1027: 4710!Alvarez Vega Jennifer!Empleado!1!17!0000000000!!Activo!!!8!14/03/2026!!!
L1028: 4710!Herrera Vega Iker Khaled!Beneficiario!1!17!4425652671!!Activo!25/11/2025!12!8!26/05/2026!!!
```
</details>

## 6. Registros Duplicados Dentro de la Misma Rama (2)

| Línea Orig. | No. Emp | Nombre Completo | Relación | Dep. | Teléfono | Estatus | Motivo |
| :---: | :---: | :--- | :---: | :--- | :---: | :---: | :--- |
| L2083 | `7381` | Silis Garcia Daniela Alejandra | Beneficiario | 17 (DIF) | 4423392024 | Activo | Duplicado de L2079 ('Silis García Daniela Alejandra', Beneficiario) dentro de la rama #7381. |
| L2153 | `6061` | ALFREDO MEDINA RAMIREZ | Beneficiario | 2 (SERVICIOS PUBLICOS / SERVICIOS DE LA CIUDAD) | 000000000 | Activo | Duplicado de L1474 ('ALFREDO MEDINA RAMIREZ', Empleado) dentro de la rama #6061. |

<details>
<summary>Ver líneas originales exactas (respaldo crudo para re-alta)</summary>

```text
L2083: 7381!Silis Garcia Daniela Alejandra!Beneficiario!1!17!4423392024!!Activo!03/01/2026!12!!!!!
L2153: 6061!ALFREDO MEDINA RAMIREZ!Beneficiario!1!2!000000000!!Activo!27/10/2026!Jared Manuel Castro!!!!
```
</details>

## 7. Duplicados Entre Distintas Ramas (7)

| Línea Orig. | No. Emp | Nombre Completo | Relación | Dep. | Teléfono | Estatus | Motivo |
| :---: | :---: | :--- | :---: | :--- | :---: | :---: | :--- |
| L1717 | `6552` | Anaya Mandujano Jesus | Empleado | 2 (SERVICIOS PUBLICOS / SERVICIOS DE LA CIUDAD) | 4427387966 | Activo | El titular 'Anaya Mandujano Jesus' aparece en múltiples números de empleado (#6552, #6652). Rama movida para unificación administrativa. |
| L1793 | `6652` | ANAYA MANDUJANO JESUS | Empleado | 2 (SERVICIOS PUBLICOS / SERVICIOS DE LA CIUDAD) | 5555555555 | Activo | El titular 'ANAYA MANDUJANO JESUS' aparece en múltiples números de empleado (#6552, #6652). Rama movida para unificación administrativa. |
| L1794 | `6652` | Rivera Arteaga Juana | Beneficiario | 2 (SERVICIOS PUBLICOS / SERVICIOS DE LA CIUDAD) | 4427386966 | Activo | El titular 'ANAYA MANDUJANO JESUS' aparece en múltiples números de empleado (#6552, #6652). Rama movida para unificación administrativa. |
| L1889 | `6883` | Barron Osornio Alexa Aitana | Beneficiario | 17 (DIF) | 4424947768 | Activo | Persona duplicada: ya existe en rama #2281 como Beneficiario ('Barron Osornio Alexa Aitana'). |
| L1890 | `6883` | Barron Osornio Aidan Thiago | Beneficiario | 17 (DIF) | 4424947768 | Activo | Persona duplicada: ya existe en rama #2281 como Beneficiario ('Barron Osornio Aidan Thiago'). |
| L1891 | `6883` | Barron Mendoza Adan | Beneficiario | 17 (DIF) | 4428383148 | Activo | Persona duplicada: ya existe en rama #2281 como Empleado ('Barrón Mendoza Adan'). |
| L1944 | `7046` | Marmolejo Miranda Fernando | Beneficiario | 7 (DESARROLLO SOCIAL / PROGRAMAS SOCIALES) | 4425793536 | Activo | Persona duplicada: ya existe en rama #7489 como Empleado ('MARMOLEJO MIRANDA FERNANDO'). |

<details>
<summary>Ver líneas originales exactas (respaldo crudo para re-alta)</summary>

```text
L1717: 6552!Anaya Mandujano Jesus!Empleado!1!2!4427387966!!Activo!04/11/2025!6!!!!!
L1793: 6652!ANAYA MANDUJANO JESUS!Empleado!1!2!5555555555!!Activo!04/12/2025!8!8!04/12/2025!!!
L1794: 6652!Rivera Arteaga Juana!Beneficiario!1!2!4427386966!!Activo!24/02/2026!12!!!!!
L1889: 6883!Barron Osornio Alexa Aitana!Beneficiario!1!17!4424947768!!Activo!29/09/2025!10!!!!!
L1890: 6883!Barron Osornio Aidan Thiago!Beneficiario!1!17!4424947768!!Activo!20/10/2025!12!!!!!
L1891: 6883!Barron Mendoza Adan!Beneficiario!1!17!4428383148!!Activo!06/02/2026!6!!!!!
L1944: 7046!Marmolejo Miranda Fernando!Beneficiario!1!7!4425793536!!Activo!03/01/2026!10!!!!!
```
</details>

## 8. Nombres con Caracteres No Alfabéticos (1)

| Línea Orig. | No. Emp | Nombre Completo | Relación | Dep. | Teléfono | Estatus | Motivo |
| :---: | :---: | :--- | :---: | :--- | :---: | :---: | :--- |
| L2144 | `109` | MA. DOMINGA MENDOZA RODRIGUEZ | Beneficiario | 27 (SERVICIOS PUBLICOS / PRESERVACION DE INFRAESTRUCTURA) | 000000000 | Activo | El nombre 'MA. DOMINGA MENDOZA RODRIGUEZ' contiene caracteres no permitidos (puntos o símbolos) por la regla de nombres puros. |

<details>
<summary>Ver líneas originales exactas (respaldo crudo para re-alta)</summary>

```text
L2144: 109!MA. DOMINGA MENDOZA RODRIGUEZ!Beneficiario!1!27!000000000!!Activo!19/10/2026!Jared Manuel Castro!!!!
```
</details>

