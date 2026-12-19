-- =====================================================
-- PRUEBAS DE FUNCIONAMIENTO - Farmacia (PostgreSQL)
-- Ejecutar DESPUÉS de farmacia_objetos.sql.
-- Selecciona y ejecuta cada paso por separado en el Query Tool
-- (botón Execute o F5) para ver el resultado de cada uno.
-- La venta nueva es la número 3 (las de prueba son la 1 y la 2).
-- Si repites las pruebas, ajusta ese número.
-- =====================================================


-- -----------------------------------------------------
-- PASO 1: estado inicial
-- -----------------------------------------------------
select idmedicamentos, nombre, precio, stock from medicamentos order by idmedicamentos;
-- Esperado: Paracetamol 200, Ibuprofeno 150, Amoxicilina 100, Loratadina 80


-- -----------------------------------------------------
-- PASO 2: crear una venta (procedimiento sp_crear_venta)
-- -----------------------------------------------------
call sp_crear_venta(3, 2, null);
-- Esperado: devuelve p_venta_id = 3


-- -----------------------------------------------------
-- PASO 3: TRIGGERS de stock y total
--   trg_validar_stock, trg_actualizar_stock, trg_recalcular_total
-- -----------------------------------------------------
call sp_agregar_detalle_venta(3, 1, 10);   -- 10 Paracetamol
call sp_agregar_detalle_venta(3, 4, 5);    -- 5 Loratadina

select idmedicamentos, nombre, stock from medicamentos order by idmedicamentos;
-- Esperado: Paracetamol 190 y Loratadina 75 (el trigger descontó el stock)

select id, total from ventas where id = 3;
-- Esperado: total = 8.00 (10 x 0.50 + 5 x 0.60), calculado por el trigger


-- -----------------------------------------------------
-- PASO 4: TRIGGER trg_validar_stock (stock insuficiente)
-- El bloque captura el error para mostrar el mensaje del trigger.
-- Ver el mensaje en la pestaña "Messages" de pgAdmin.
-- -----------------------------------------------------
do $$
begin
    call sp_agregar_detalle_venta(3, 2, 99999);
exception when others then
    raise notice 'Rechazado por el trigger: %', sqlerrm;
end;
$$;
-- Esperado: "Stock insuficiente: disponible 150, solicitado 99999"


-- -----------------------------------------------------
-- PASO 5: TRIGGER trg_auditar_precio
-- -----------------------------------------------------
update medicamentos set precio = 0.55 where idmedicamentos = 1;

select * from auditoria order by id desc;
-- Esperado: una fila con "Medicamento 1 (Paracetamol 500mg): precio 0.50 -> 0.55"


-- -----------------------------------------------------
-- PASO 6: TRIGGER trg_validar_medicamento (precio y stock inválidos)
-- -----------------------------------------------------
do $$
begin
    update medicamentos set precio = -5 where idmedicamentos = 1;
exception when others then
    raise notice 'Rechazado por el trigger: %', sqlerrm;
end;
$$;
-- Esperado: "El precio debe ser mayor que cero (recibido: -5.00)"

do $$
begin
    update medicamentos set stock = -1 where idmedicamentos = 1;
exception when others then
    raise notice 'Rechazado por el trigger: %', sqlerrm;
end;
$$;
-- Esperado: "El stock no puede ser negativo (recibido: -1)"


-- -----------------------------------------------------
-- PASO 7: TRIGGER trg_actualizar_stock al anular la venta
-- -----------------------------------------------------
call sp_anular_venta(3);

select idmedicamentos, nombre, stock from medicamentos order by idmedicamentos;
-- Esperado: Paracetamol 200 y Loratadina 80 (el stock se devolvió)

select * from ventas;
-- Esperado: solo quedan las ventas 1 y 2


-- -----------------------------------------------------
-- PASO 8: otros procedimientos
-- -----------------------------------------------------
call sp_registrar_cliente('Pedro Alvarado', '0961112233', 'Av. 6 de Diciembre');
select * from cliente order by id;

call sp_reponer_stock(3, 50);
select nombre, stock from medicamentos where idmedicamentos = 3;
-- Esperado: Amoxicilina 150


-- -----------------------------------------------------
-- PASO 9: funciones
-- -----------------------------------------------------
select fn_total_venta(1) as total_venta_1;            -- 2.25
select fn_total_gastado_cliente(1) as gastado_maria;  -- 2.25


-- -----------------------------------------------------
-- PASO 10: vistas
-- -----------------------------------------------------
select * from v_detalle_ventas order by venta;
select * from v_resumen_ventas order by venta;
select * from v_inventario_medicamentos order by idmedicamentos;
select * from v_ventas_por_empleado order by empleado_id;
select * from v_medicamentos_mas_vendidos;


-- -----------------------------------------------------
-- PASO 11: índices (comprobar que se usan)
-- Con tablas tan pequeñas PostgreSQL puede preferir un Seq Scan;
-- para forzar el uso del índice en la prueba:
-- -----------------------------------------------------
set enable_seqscan = off;
explain select * from ventas where fecha = '2026-11-10';
explain select * from medicamentos where nombre = 'Paracetamol 500mg';
set enable_seqscan = on;
-- Esperado: "Index Scan" / "Bitmap Index Scan" usando idx_ventas_fecha e idx_medicamentos_nombre


-- -----------------------------------------------------
-- PASO 12: roles y permisos
-- Se prueba con SET ROLE desde el usuario administrador (postgres).
-- -----------------------------------------------------
set role usr_caja1;
select * from medicamentos;                       -- permitido
do $$
begin
    update medicamentos set precio = 9.99 where idmedicamentos = 1;
exception when others then
    raise notice 'Cajero rechazado: %', sqlerrm;
end;
$$;                                               -- "permission denied"
reset role;

set role usr_audit1;
select * from v_resumen_ventas;                   -- permitido
do $$
begin
    insert into cliente (nombre) values ('Intruso');
exception when others then
    raise notice 'Auditor rechazado: %', sqlerrm;
end;
$$;                                               -- "permission denied"
reset role;
