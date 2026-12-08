-- =====================================================================
-- DUOC UC | PRY2205 Consulta de Bases de Datos | Exp3 - Semana 7
-- Actividad formativa: "Optimizando consultas SQL" (caso SpaceLive)
-- Grupo 17 | Integrantes: Javiera Saavedra Perez y Daniel Campos Perez
-- Ejecutar conectado como PRY2205_S7 (conexion PRY2205_ACTIVIDAD_S7),
-- despues de CreaEsquemaPoblado.sql, como script completo (F5).
-- =====================================================================
SET DEFINE OFF
-- Separador de miles '.' para los formatos $1.234.567 de las figuras.
ALTER SESSION SET NLS_NUMERIC_CHARACTERS = ',.';

-- =====================================================================
-- CASO 1: BONIFICACION DE TRABAJADORES
-- =====================================================================

-- Sinonimos privados exigidos: TRABAJADOR, BONO_ANTIGUEDAD, TICKETS_CONCIERTO.
CREATE OR REPLACE SYNONYM syn_trabajador      FOR trabajador;
CREATE OR REPLACE SYNONYM syn_bono_antiguedad FOR bono_antiguedad;
CREATE OR REPLACE SYNONYM syn_tickets         FOR tickets_concierto;

-- Se limpia el reporte y se reinicia SEQ_DET_BONIF (inicio 100, incremento 10)
-- para que el script pueda ejecutarse mas de una vez con el mismo resultado.
DELETE FROM detalle_bonificaciones_trabajador;
COMMIT;

BEGIN
  EXECUTE IMMEDIATE 'DROP SEQUENCE seq_det_bonif';
EXCEPTION
  WHEN OTHERS THEN
    IF SQLCODE != -2289 THEN RAISE; END IF;   -- -2289: la secuencia no existe
END;
/
CREATE SEQUENCE seq_det_bonif START WITH 100 INCREMENT BY 10 NOCYCLE NOCACHE;

-- Reglas:
--  * Una fila por ticket; los trabajadores sin tickets se conservan (LEFT JOIN)
--    y muestran 'No hay info'.
--  * Bonificacion por ticket: <= 50.000 -> 0 | > 50.000 y <= 100.000 -> 5%
--    | > 100.000 -> 7%.
--  * Simulacion por antiguedad con NON-EQUIJOIN contra BONO_ANTIGUEDAD
--    (PORCENTAJE esta guardado como fraccion: 0,05 / 0,06 / 0,08 / 0,1).
--    Los tramos tienen huecos (0-1 y 9 anos): sin tramo se conserva el sueldo.
--  * Filtros: descuento de isapre > 4% y edad < 50 anos.
--  * Fechas parametricas con SYSDATE (sin fechas fijas).
INSERT INTO detalle_bonificaciones_trabajador
  (num, rut, nombre_trabajador, sueldo_base, num_ticket, direccion,
   sistema_salud, monto, bonif_x_ticket, simulacion_x_ticket,
   simulacion_antiguedad)
SELECT seq_det_bonif.NEXTVAL                                     AS num,
       q.rut                                                     AS rut,
       q.nombre_trabajador                                       AS nombre_trabajador,
       TO_CHAR(q.sueldo, 'FM$999G999G999G990')                   AS sueldo_base,
       q.num_ticket                                              AS num_ticket,
       q.direccion                                               AS direccion,
       q.sistema_salud                                           AS sistema_salud,
       TO_CHAR(q.monto, 'FM$999G999G999G990')                    AS monto,
       TO_CHAR(q.bono_ticket, 'FM$999G999G999G990')              AS bonif_x_ticket,
       TO_CHAR(q.sueldo + q.bono_ticket, 'FM$999G999G999G990')   AS simulacion_x_ticket,
       TO_CHAR(q.sueldo_antiguedad, 'FM$999G999G999G990')        AS simulacion_antiguedad
FROM (
  SELECT TO_CHAR(t.numrut, 'FM9999999990') || '-' || t.dvrut      AS rut,
         INITCAP(t.nombre || ' ' || t.appaterno || ' ' || t.apmaterno)
                                                                 AS nombre_trabajador,
         t.sueldo_base                                           AS sueldo,
         NVL(TO_CHAR(k.nro_ticket), 'No hay info')               AS num_ticket,
         INITCAP(t.direccion)                                    AS direccion,
         i.nombre_isapre                                         AS sistema_salud,
         NVL(k.monto_ticket, 0)                                  AS monto,
         ROUND(CASE
                 WHEN k.monto_ticket > 100000 THEN k.monto_ticket * 0.07
                 WHEN k.monto_ticket >  50000 THEN k.monto_ticket * 0.05
                 ELSE 0
               END)                                              AS bono_ticket,
         ROUND(t.sueldo_base * (1 + NVL(b.porcentaje, 0)))       AS sueldo_antiguedad
  FROM syn_trabajador t
  JOIN isapre i
    ON i.cod_isapre = t.cod_isapre
  LEFT JOIN syn_tickets k
    ON k.numrut_t = t.numrut
  LEFT JOIN syn_bono_antiguedad b
    ON TRUNC(MONTHS_BETWEEN(TRUNC(SYSDATE), t.fecing) / 12)
       BETWEEN b.limite_inferior AND b.limite_superior
  WHERE i.porc_descto_isapre > 4
    AND t.fecnac IS NOT NULL
    AND MONTHS_BETWEEN(TRUNC(SYSDATE), t.fecnac) / 12 < 50
  ORDER BY NVL(k.monto_ticket, 0) DESC, nombre_trabajador ASC, k.nro_ticket ASC
) q;
COMMIT;

-- Reporte (Figura 3): monto descendente y nombre ascendente.
-- MONTO se guarda como texto ('$158.000'), por eso se convierte a numero
-- para que el orden sea numerico y no alfabetico.
SELECT *
FROM detalle_bonificaciones_trabajador
ORDER BY TO_NUMBER(REPLACE(REPLACE(monto, '$', ''), '.', '')) DESC,
         nombre_trabajador ASC,
         num ASC;

-- =====================================================================
-- CASO 2 - ETAPA 1: VISTA V_AUMENTOS_ESTUDIOS
-- =====================================================================

-- Dos sinonimos privados a eleccion.
CREATE OR REPLACE SYNONYM syn_bono_escolar        FOR bono_escolar;
CREATE OR REPLACE SYNONYM syn_asignacion_familiar FOR asignacion_familiar;

-- Trabajadores CAJERO, mas los que tienen 1 o 2 cargas familiares
-- (cantidad calculada con subconsulta agrupada sobre ASIGNACION_FAMILIAR).
-- PORC_BONO esta guardado como entero (1..6), por eso se divide por 100.
CREATE OR REPLACE VIEW v_aumentos_estudios AS
SELECT TO_CHAR(t.numrut, 'FM99G999G990')                           AS rut_trabajador,
       INITCAP(t.nombre || ' ' || t.appaterno || ' ' || t.apmaterno) AS trabajador,
       e.descrip                                                   AS descrip,
       TO_CHAR(NVL(e.porc_bono, 0), 'FM0000000')                   AS pct_estudios,
       t.sueldo_base                                               AS sueldo_actual,
       ROUND(t.sueldo_base * NVL(e.porc_bono, 0) / 100)            AS aumento,
       TO_CHAR(ROUND(t.sueldo_base * (1 + NVL(e.porc_bono, 0) / 100)),
               'FM$999G999G999G990')                               AS sueldo_aumentado
FROM syn_trabajador t
JOIN syn_bono_escolar e
  ON e.id_escolar = t.id_escolaridad_t
LEFT JOIN tipo_trabajador tt   -- LEFT: no se pierde a quien tenga cargas sin categoria
  ON tt.id_categoria = t.id_categoria_t
WHERE UPPER(tt.desc_categoria) = 'CAJERO'
   OR t.numrut IN (SELECT a.numrut_t
                   FROM syn_asignacion_familiar a
                   GROUP BY a.numrut_t
                   HAVING COUNT(*) BETWEEN 1 AND 2)
ORDER BY e.porc_bono ASC, trabajador ASC
WITH READ ONLY;

-- Consulta de la vista (Figura 5): porcentaje de estudios y nombre ascendente.
SELECT *
FROM v_aumentos_estudios
ORDER BY pct_estudios ASC, trabajador ASC;

-- =====================================================================
-- CASO 2 - ETAPA 2: OPTIMIZACION DE CONSULTAS CON INDICES
-- =====================================================================

-- Se eliminan los indices de este ejercicio si existen, para poder
-- comparar el plan ANTES y DESPUES en cada ejecucion del script.
BEGIN
  FOR r IN (SELECT index_name
            FROM user_indexes
            WHERE index_name IN ('IDX_TRABAJADOR_APM', 'IDX_TRABAJADOR_APM_2')) LOOP
    EXECUTE IMMEDIATE 'DROP INDEX ' || r.index_name;
  END LOOP;
END;
/

DELETE FROM plan_table
WHERE statement_id IN ('S7_ANTES_1', 'S7_ANTES_2', 'S7_DESPUES_1',
                       'S7_DESPUES_2', 'S7_HINT_1', 'S7_HINT_2');

-- ---------- ANTES de los indices ----------
-- Consulta 1 (Figura 6)
EXPLAIN PLAN SET STATEMENT_ID = 'S7_ANTES_1' FOR
SELECT numrut, fecnac, t.nombre, appaterno, t.apmaterno
FROM trabajador t JOIN isapre i
  ON (i.cod_isapre = t.cod_isapre)
WHERE t.apmaterno = 'CASTILLO'
ORDER BY 3;
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY('PLAN_TABLE', 'S7_ANTES_1', 'TYPICAL'));

-- Consulta 2 (Figura 7)
EXPLAIN PLAN SET STATEMENT_ID = 'S7_ANTES_2' FOR
SELECT numrut, fecnac, t.nombre, appaterno, t.apmaterno
FROM trabajador t JOIN isapre i
  ON (i.cod_isapre = t.cod_isapre)
WHERE UPPER(t.apmaterno) = 'CASTILLO'
ORDER BY 3;
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY('PLAN_TABLE', 'S7_ANTES_2', 'TYPICAL'));

-- Analisis del plan:
--  * Ambas consultas hacen TABLE ACCESS FULL sobre TRABAJADOR, porque no
--    existe un indice sobre APMATERNO: Oracle debe leer toda la tabla y
--    filtrar fila por fila (Filter Predicates).
--  * Consulta 1: el filtro compara la columna directa -> basta un indice
--    B-Tree sobre APMATERNO.
--  * Consulta 2: el filtro aplica UPPER() a la columna; un B-Tree normal
--    sobre APMATERNO NO sirve, porque el indice guarda el valor original y
--    no UPPER(apmaterno). Se necesita un indice basado en funcion.

-- Indice 1: B-Tree para la consulta 1 (Figura 8).
CREATE INDEX idx_trabajador_apm   ON trabajador (apmaterno);
-- Indice 2: basado en funcion para la consulta 2 (Figura 9).
CREATE INDEX idx_trabajador_apm_2 ON trabajador (UPPER(apmaterno));

-- Estadisticas actualizadas para que el optimizador considere los indices.
BEGIN
  DBMS_STATS.GATHER_TABLE_STATS(USER, 'TRABAJADOR', cascade => TRUE);
END;
/

-- ---------- DESPUES de los indices ----------
-- Esperado: INDEX RANGE SCAN sobre IDX_TRABAJADOR_APM y
-- TABLE ACCESS BY INDEX ROWID BATCHED sobre TRABAJADOR.
EXPLAIN PLAN SET STATEMENT_ID = 'S7_DESPUES_1' FOR
SELECT numrut, fecnac, t.nombre, appaterno, t.apmaterno
FROM trabajador t JOIN isapre i
  ON (i.cod_isapre = t.cod_isapre)
WHERE t.apmaterno = 'CASTILLO'
ORDER BY 3;
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY('PLAN_TABLE', 'S7_DESPUES_1', 'TYPICAL'));

-- Esperado: INDEX RANGE SCAN sobre IDX_TRABAJADOR_APM_2
-- (Access Predicates: UPPER(APMATERNO)='CASTILLO').
EXPLAIN PLAN SET STATEMENT_ID = 'S7_DESPUES_2' FOR
SELECT numrut, fecnac, t.nombre, appaterno, t.apmaterno
FROM trabajador t JOIN isapre i
  ON (i.cod_isapre = t.cod_isapre)
WHERE UPPER(t.apmaterno) = 'CASTILLO'
ORDER BY 3;
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY('PLAN_TABLE', 'S7_DESPUES_2', 'TYPICAL'));

-- Comprobacion adicional: en tablas muy pequenas Oracle a veces sigue
-- prefiriendo FULL. Con el hint INDEX se verifica que cada indice
-- es utilizable por su consulta.
EXPLAIN PLAN SET STATEMENT_ID = 'S7_HINT_1' FOR
SELECT /*+ INDEX(t idx_trabajador_apm) */
       numrut, fecnac, t.nombre, appaterno, t.apmaterno
FROM trabajador t JOIN isapre i
  ON (i.cod_isapre = t.cod_isapre)
WHERE t.apmaterno = 'CASTILLO'
ORDER BY 3;
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY('PLAN_TABLE', 'S7_HINT_1', 'TYPICAL'));

EXPLAIN PLAN SET STATEMENT_ID = 'S7_HINT_2' FOR
SELECT /*+ INDEX(t idx_trabajador_apm_2) */
       numrut, fecnac, t.nombre, appaterno, t.apmaterno
FROM trabajador t JOIN isapre i
  ON (i.cod_isapre = t.cod_isapre)
WHERE UPPER(t.apmaterno) = 'CASTILLO'
ORDER BY 3;
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY('PLAN_TABLE', 'S7_HINT_2', 'TYPICAL'));

-- =====================================================================
-- VALIDACIONES FINALES
-- =====================================================================
SELECT COUNT(*) AS total_bonificaciones FROM detalle_bonificaciones_trabajador;
SELECT COUNT(*) AS total_vista          FROM v_aumentos_estudios;

SELECT synonym_name, table_name
FROM user_synonyms
WHERE synonym_name LIKE 'SYN_%'
ORDER BY synonym_name;

SELECT sequence_name, min_value, increment_by, last_number
FROM user_sequences
WHERE sequence_name = 'SEQ_DET_BONIF';

SELECT index_name, index_type, status
FROM user_indexes
WHERE index_name IN ('IDX_TRABAJADOR_APM', 'IDX_TRABAJADOR_APM_2')
ORDER BY index_name;

SELECT view_name, read_only
FROM user_views
WHERE view_name = 'V_AUMENTOS_ESTUDIOS';

COMMIT;

-- Conclusion:
--  * Los sinonimos privados ocultan el nombre real de las tablas y
--    simplifican las referencias en las consultas.
--  * La secuencia SEQ_DET_BONIF genera el identificador NUM del reporte
--    sin depender de MAX()+1.
--  * La vista V_AUMENTOS_ESTUDIOS encapsula una consulta compleja y, al ser
--    WITH READ ONLY, impide modificar datos a traves de ella.
--  * El indice B-Tree sirve al filtro directo sobre APMATERNO y el indice
--    basado en funcion sirve al filtro con UPPER(APMATERNO); ambos cambian
--    el TABLE ACCESS FULL por un INDEX RANGE SCAN.
