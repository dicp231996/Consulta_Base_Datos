/* =====================================================================
   PRY2205 - Consulta de Bases de Datos
   Experiencia 2 - Semana 6 - Actividad sumativa
   "Insertando, eliminando y manipulando datos" - BANK OF BONK
   Conexión: PRY2205_ACTIVIDAD_S6 (usuario PRY2205_S6)
   ===================================================================== */

ALTER SESSION SET nls_date_format = 'DD/MM/YYYY';


/* =====================================================================
   CASO 1: REPORTERÍA DE CLIENTES
   - Transacciones del año calendario anterior al de ejecución
     (se obtiene con TRUNC(SYSDATE,'YYYY'), sin fechas fijas).
   - Tarjetas con al menos &CANT_MIN_TRANSACCIONES transacciones
     INTERSECT tarjetas con al menos un Avance o Súper Avance.
   ===================================================================== */
SELECT
    INITCAP(TRIM(c.pnombre)) || ' ' ||
    INITCAP(TRIM(c.appaterno)) ||
    NVL2(TRIM(c.apmaterno), ' ' || INITCAP(TRIM(c.apmaterno)), NULL)      AS "Nombre Cliente",
    TO_CHAR(c.numrun, 'FM99G999G999', 'NLS_NUMERIC_CHARACTERS='',.''')
        || '-' || UPPER(c.dvrun)                                          AS "RUT Cliente",
    TO_CHAR(c.fecha_inscripcion, 'MM-YYYY')                               AS "Fecha Inscripción",
    CASE
        WHEN c.cod_region IN (1, 2, 3, 4, 15)          THEN 'Norte'
        WHEN c.cod_region IN (5, 6, 7, 8, 13, 16)      THEN 'Centro'
        WHEN c.cod_region IN (9, 10, 11, 12, 14)       THEN 'Sur'
        ELSE 'Sin Clasificar'
    END                                                                   AS "Zona Cliente",
    tc.nombre_tipo_cliente                                                AS "Tipo Cliente",
    COUNT(ttc.nro_transaccion)                                            AS "Transacciones",
    t.nro_tarjeta                                                         AS "Número Tarjeta",
    TO_CHAR(t.cupo_compra, 'FM$99G999G999', 'NLS_NUMERIC_CHARACTERS='',.''')
                                                                          AS "Cupo Compra",
    TO_CHAR(t.cupo_disp_compra, 'FM$99G999G999', 'NLS_NUMERIC_CHARACTERS='',.''')
                                                                          AS "Cupo Disponible",
    NVL(ROUND(t.cupo_disp_compra / NULLIF(t.cupo_compra, 0) * 100), 0)    AS "Disponibilidad %"
FROM cliente c
    JOIN tipo_cliente tc
        ON tc.cod_tipo_cliente = c.cod_tipo_cliente
    JOIN tarjeta_cliente t
        ON t.numrun = c.numrun
    JOIN transaccion_tarjeta_cliente ttc
        ON ttc.nro_tarjeta = t.nro_tarjeta
WHERE ttc.fecha_transaccion >= ADD_MONTHS(TRUNC(SYSDATE, 'YYYY'), -12)
  AND ttc.fecha_transaccion <  TRUNC(SYSDATE, 'YYYY')
  AND t.nro_tarjeta IN (
        /* Tarjetas que alcanzan la cantidad mínima de transacciones */
        SELECT tr.nro_tarjeta
          FROM transaccion_tarjeta_cliente tr
         WHERE tr.fecha_transaccion >= ADD_MONTHS(TRUNC(SYSDATE, 'YYYY'), -12)
           AND tr.fecha_transaccion <  TRUNC(SYSDATE, 'YYYY')
         GROUP BY tr.nro_tarjeta
        HAVING COUNT(*) >= &CANT_MIN_TRANSACCIONES
        INTERSECT
        /* Tarjetas con al menos un Avance o Súper Avance en Efectivo */
        SELECT tr.nro_tarjeta
          FROM transaccion_tarjeta_cliente tr
          JOIN tipo_transaccion_tarjeta tt
            ON tt.cod_tptran_tarjeta = tr.cod_tptran_tarjeta
         WHERE tr.fecha_transaccion >= ADD_MONTHS(TRUNC(SYSDATE, 'YYYY'), -12)
           AND tr.fecha_transaccion <  TRUNC(SYSDATE, 'YYYY')
           AND UPPER(tt.nombre_tptran_tarjeta) LIKE '%AVANCE EN EFECTIVO%'
      )
GROUP BY c.pnombre, c.appaterno, c.apmaterno, c.numrun, c.dvrun,
         c.fecha_inscripcion, c.cod_region, tc.nombre_tipo_cliente,
         t.nro_tarjeta, t.cupo_compra, t.cupo_disp_compra
HAVING COUNT(ttc.nro_transaccion) > 0
ORDER BY "Transacciones" DESC, "Zona Cliente" ASC, "Nombre Cliente" ASC;


/* =====================================================================
   CASO 2: RESUMEN DE COMPRA
   - Clientes inscritos en los 10 años calendario anteriores al actual.
   - Deben tener al menos una tarjeta (JOIN a TARJETA_CLIENTE).
   - Monto acumulado sólo de transacciones del año calendario anterior
     (LEFT JOIN: los clientes sin transacciones quedan con $0).
   ===================================================================== */

-- Se limpia la tabla para que el proceso pueda re-ejecutarse
DELETE FROM resumen_compra_avance_puntos;

INSERT INTO resumen_compra_avance_puntos
      (run_cliente, nombre_cliente, monto_compras_avances,
       categorizacion_cliente, puntos)
SELECT
    TO_CHAR(c.numrun, 'FM99G999G999', 'NLS_NUMERIC_CHARACTERS='',.''')
        || '-' || LOWER(c.dvrun)                                          AS run_cliente,
    INITCAP(TRIM(c.pnombre)) ||
    NVL2(TRIM(c.snombre),   ' ' || INITCAP(TRIM(c.snombre)),   NULL) || ' ' ||
    INITCAP(TRIM(c.appaterno)) ||
    NVL2(TRIM(c.apmaterno), ' ' || INITCAP(TRIM(c.apmaterno)), NULL)      AS nombre_cliente,
    TO_CHAR(NVL(SUM(ttc.monto_transaccion), 0), 'FM$99G999G999',
            'NLS_NUMERIC_CHARACTERS='',.''')                              AS monto_compras_avances,
    CASE
        WHEN NVL(SUM(ttc.monto_transaccion), 0) <=    99999 THEN 'SIN CATEGORIA'
        WHEN NVL(SUM(ttc.monto_transaccion), 0) <=  1000000 THEN 'BRONCE'
        WHEN NVL(SUM(ttc.monto_transaccion), 0) <=  4000000 THEN 'PLATA'
        WHEN NVL(SUM(ttc.monto_transaccion), 0) <=  8000000 THEN 'SILVER'
        WHEN NVL(SUM(ttc.monto_transaccion), 0) <= 15000000 THEN 'GOLD'
        ELSE 'PLATINUM'
    END                                                                   AS categorizacion_cliente,
    0                                                                     AS puntos
FROM cliente c
    JOIN tarjeta_cliente t
        ON t.numrun = c.numrun
    LEFT JOIN transaccion_tarjeta_cliente ttc
        ON  ttc.nro_tarjeta = t.nro_tarjeta
        AND ttc.fecha_transaccion >= ADD_MONTHS(TRUNC(SYSDATE, 'YYYY'), -12)
        AND ttc.fecha_transaccion <  TRUNC(SYSDATE, 'YYYY')
WHERE c.fecha_inscripcion >= ADD_MONTHS(TRUNC(SYSDATE, 'YYYY'), -120)
  AND c.fecha_inscripcion <  TRUNC(SYSDATE, 'YYYY')
GROUP BY c.numrun, c.dvrun, c.pnombre, c.snombre, c.appaterno, c.apmaterno;

COMMIT;

-- Verificación del Caso 2
SELECT *
  FROM resumen_compra_avance_puntos
 ORDER BY nombre_cliente ASC;


/* =====================================================================
   CASO 3: CÁLCULO DE PUNTOS
   - Sólo clientes con categoría distinta de SIN CATEGORIA y con al
     menos una tarjeta con cupo de compra >= $1.000.000 (subconsulta
     en el WHERE).
   - Puntos = monto del año calendario anterior / 10.000 * 250,
     redondeado (subconsulta correlacionada en el SET).
   ===================================================================== */
UPDATE resumen_compra_avance_puntos r
   SET r.puntos = NVL((
            SELECT ROUND(SUM(ttc.monto_transaccion) / 10000 * 250)
              FROM cliente c
              JOIN tarjeta_cliente t
                ON t.numrun = c.numrun
              JOIN transaccion_tarjeta_cliente ttc
                ON ttc.nro_tarjeta = t.nro_tarjeta
             WHERE c.numrun = TO_NUMBER(REPLACE(SUBSTR(r.run_cliente, 1,
                                   INSTR(r.run_cliente, '-') - 1), '.', ''))
               AND ttc.fecha_transaccion >= ADD_MONTHS(TRUNC(SYSDATE, 'YYYY'), -12)
               AND ttc.fecha_transaccion <  TRUNC(SYSDATE, 'YYYY')
             GROUP BY c.numrun
        ), 0)
 WHERE r.categorizacion_cliente <> 'SIN CATEGORIA'
   AND TO_NUMBER(REPLACE(SUBSTR(r.run_cliente, 1,
                 INSTR(r.run_cliente, '-') - 1), '.', '')) IN (
            SELECT t.numrun
              FROM tarjeta_cliente t
             WHERE t.cupo_compra >= 1000000
       );

COMMIT;

-- Verificación del Caso 3
SELECT *
  FROM resumen_compra_avance_puntos
 ORDER BY nombre_cliente ASC;
