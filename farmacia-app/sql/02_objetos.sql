-- =====================================================
-- BASE DE DATOS FARMACIA - OBJETOS AVANZADOS (PostgreSQL)
-- Ejecutar en el Query Tool conectado a la base "Farmacia",
-- DESPUÉS del script de tablas y datos de prueba.
-- Orden: auditoría -> índices -> funciones -> vistas ->
--        procedimientos -> triggers -> roles y permisos
-- =====================================================


-- =====================================================
-- 0. TABLA DE AUDITORÍA (la usan los triggers)
-- =====================================================

create table auditoria (
    id         int generated always as identity primary key,
    tabla      varchar(45) not null,
    operacion  varchar(10) not null,
    usuario    varchar(60) not null,
    fecha      timestamp not null default now(),
    detalle    text
);


-- =====================================================
-- 1. ÍNDICES (7)
-- =====================================================

-- Consultas de ventas por cliente (JOIN y filtros)
create index idx_ventas_cliente on ventas (cliente_id);

-- Consultas de ventas por empleado
create index idx_ventas_empleados on ventas (empleados_id);

-- Reportes por rango de fechas
create index idx_ventas_fecha on ventas (fecha);

-- Medicamentos de un proveedor
create index idx_medicamentos_proveedores on medicamentos (proveedores_id);

-- Búsqueda de medicamentos por nombre
create index idx_medicamentos_nombre on medicamentos (nombre);

-- Ventas en las que aparece un medicamento (la PK de detalle_venta
-- solo cubre la búsqueda por ventas_id)
create index idx_detalle_medicamentos on detalle_venta (medicamentos_idmedicamentos);

-- Búsqueda de clientes por nombre
create index idx_cliente_nombre on cliente (nombre);


-- =====================================================
-- 2. FUNCIONES PERSONALIZADAS (2)
-- =====================================================

-- 2.1 Total de una venta calculado desde su detalle
create or replace function fn_total_venta(p_venta_id int)
returns numeric(10,2)
language plpgsql
as $$
declare
    v_total numeric(10,2);
begin
    select coalesce(sum(cantidad * precio_unitario), 0)
    into v_total
    from detalle_venta
    where ventas_id = p_venta_id;

    return v_total;
end;
$$;

-- 2.2 Total gastado por un cliente en todas sus compras
create or replace function fn_total_gastado_cliente(p_cliente_id int)
returns numeric(10,2)
language plpgsql
as $$
declare
    v_total numeric(10,2);
begin
    if not exists (select 1 from cliente where id = p_cliente_id) then
        raise exception 'El cliente % no existe', p_cliente_id;
    end if;

    select coalesce(sum(total), 0)
    into v_total
    from ventas
    where cliente_id = p_cliente_id;

    return v_total;
end;
$$;


-- =====================================================
-- 3. VISTAS (5)
-- =====================================================

-- 3.1 Detalle completo de cada venta
create or replace view v_detalle_ventas as
select v.id as venta,
       v.fecha,
       c.nombre as cliente,
       e.nombre as empleado,
       m.nombre as medicamento,
       d.cantidad,
       d.precio_unitario,
       (d.cantidad * d.precio_unitario) as subtotal
from ventas v
join cliente c        on c.id = v.cliente_id
join empleados e      on e.id = v.empleados_id
join detalle_venta d  on d.ventas_id = v.id
join medicamentos m   on m.idmedicamentos = d.medicamentos_idmedicamentos;

-- 3.2 Resumen de ventas (una fila por venta)
create or replace view v_resumen_ventas as
select v.id as venta,
       v.fecha,
       c.nombre as cliente,
       e.nombre as empleado,
       count(d.medicamentos_idmedicamentos) as items,
       coalesce(sum(d.cantidad), 0) as unidades,
       v.total
from ventas v
join cliente c   on c.id = v.cliente_id
join empleados e on e.id = v.empleados_id
left join detalle_venta d on d.ventas_id = v.id
group by v.id, v.fecha, c.nombre, e.nombre, v.total;

-- 3.3 Inventario con estado de stock y proveedor
create or replace view v_inventario_medicamentos as
select m.idmedicamentos,
       m.nombre as medicamento,
       p.nombre as proveedor,
       m.precio,
       m.stock,
       case
           when m.stock < 50  then 'Crítico'
           when m.stock < 100 then 'Bajo'
           else 'Normal'
       end as estado_stock
from medicamentos m
join proveedores p on p.id = m.proveedores_id;

-- 3.4 Rendimiento de ventas por empleado
create or replace view v_ventas_por_empleado as
select e.id as empleado_id,
       e.nombre as empleado,
       e.cargo,
       count(v.id) as num_ventas,
       coalesce(sum(v.total), 0) as total_vendido
from empleados e
left join ventas v on v.empleados_id = e.id
group by e.id, e.nombre, e.cargo;

-- 3.5 Medicamentos más vendidos
create or replace view v_medicamentos_mas_vendidos as
select m.idmedicamentos,
       m.nombre as medicamento,
       sum(d.cantidad) as unidades_vendidas,
       sum(d.cantidad * d.precio_unitario) as ingresos
from medicamentos m
join detalle_venta d on d.medicamentos_idmedicamentos = m.idmedicamentos
group by m.idmedicamentos, m.nombre
order by unidades_vendidas desc;


-- =====================================================
-- 4. PROCEDIMIENTOS ALMACENADOS (5)
-- =====================================================

-- 4.1 Registrar un cliente
create or replace procedure sp_registrar_cliente(
    p_nombre     varchar,
    p_telefono   varchar,
    p_direccion  varchar
)
language plpgsql
as $$
begin
    if p_nombre is null or trim(p_nombre) = '' then
        raise exception 'El nombre del cliente es obligatorio';
    end if;

    insert into cliente (nombre, telefono, direccion)
    values (trim(p_nombre), p_telefono, p_direccion);
end;
$$;

-- 4.2 Crear una venta vacía (devuelve el id generado en p_venta_id)
create or replace procedure sp_crear_venta(
    p_cliente_id   int,
    p_empleado_id  int,
    inout p_venta_id int
)
language plpgsql
as $$
begin
    if not exists (select 1 from cliente where id = p_cliente_id) then
        raise exception 'El cliente % no existe', p_cliente_id;
    end if;
    if not exists (select 1 from empleados where id = p_empleado_id) then
        raise exception 'El empleado % no existe', p_empleado_id;
    end if;

    insert into ventas (fecha, total, cliente_id, empleados_id)
    values (current_date, 0, p_cliente_id, p_empleado_id)
    returning id into p_venta_id;
end;
$$;

-- 4.3 Agregar un medicamento a una venta (usa el precio actual).
--     El stock y el total los actualizan los triggers.
create or replace procedure sp_agregar_detalle_venta(
    p_venta_id        int,
    p_medicamento_id  int,
    p_cantidad        int
)
language plpgsql
as $$
declare
    v_precio numeric(10,2);
begin
    if not exists (select 1 from ventas where id = p_venta_id) then
        raise exception 'La venta % no existe', p_venta_id;
    end if;

    select precio into v_precio
    from medicamentos
    where idmedicamentos = p_medicamento_id;

    if v_precio is null then
        raise exception 'El medicamento % no existe', p_medicamento_id;
    end if;

    if exists (select 1 from detalle_venta
               where ventas_id = p_venta_id
                 and medicamentos_idmedicamentos = p_medicamento_id) then
        raise exception 'El medicamento % ya está en la venta %', p_medicamento_id, p_venta_id;
    end if;

    insert into detalle_venta (ventas_id, medicamentos_idmedicamentos, cantidad, precio_unitario)
    values (p_venta_id, p_medicamento_id, p_cantidad, v_precio);
end;
$$;

-- 4.4 Reponer stock de un medicamento
create or replace procedure sp_reponer_stock(
    p_medicamento_id  int,
    p_cantidad        int
)
language plpgsql
as $$
begin
    if p_cantidad <= 0 then
        raise exception 'La cantidad a reponer debe ser mayor que cero';
    end if;

    update medicamentos
    set stock = stock + p_cantidad
    where idmedicamentos = p_medicamento_id;

    if not found then
        raise exception 'El medicamento % no existe', p_medicamento_id;
    end if;
end;
$$;

-- 4.5 Anular una venta (el trigger devuelve el stock)
create or replace procedure sp_anular_venta(p_venta_id int)
language plpgsql
as $$
begin
    delete from ventas where id = p_venta_id;

    if not found then
        raise exception 'La venta % no existe', p_venta_id;
    end if;
end;
$$;


-- =====================================================
-- 5. TRIGGERS (5)
-- Las funciones de trigger son "security definer" para que
-- funcionen aunque el usuario (p. ej. un cajero) no tenga
-- permiso directo para modificar medicamentos o auditoria.
-- =====================================================

-- 5.1 Validar que haya stock suficiente antes de vender
create or replace function tf_validar_stock()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
    v_stock int;
begin
    if new.cantidad <= 0 then
        raise exception 'La cantidad debe ser mayor que cero';
    end if;

    select stock into v_stock
    from medicamentos
    where idmedicamentos = new.medicamentos_idmedicamentos
    for update;

    if v_stock is null then
        raise exception 'El medicamento % no existe', new.medicamentos_idmedicamentos;
    end if;

    if v_stock < new.cantidad then
        raise exception 'Stock insuficiente: disponible %, solicitado %', v_stock, new.cantidad;
    end if;

    return new;
end;
$$;

create trigger trg_validar_stock
before insert on detalle_venta
for each row
execute function tf_validar_stock();

-- 5.2 Descontar stock al vender y devolverlo si se elimina el detalle
create or replace function tf_actualizar_stock()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
    if tg_op = 'INSERT' then
        update medicamentos
        set stock = stock - new.cantidad
        where idmedicamentos = new.medicamentos_idmedicamentos;
        return new;
    elsif tg_op = 'DELETE' then
        update medicamentos
        set stock = stock + old.cantidad
        where idmedicamentos = old.medicamentos_idmedicamentos;
        return old;
    end if;

    return null;
end;
$$;

create trigger trg_actualizar_stock
after insert or delete on detalle_venta
for each row
execute function tf_actualizar_stock();

-- 5.3 Recalcular el total de la venta cuando cambia su detalle
create or replace function tf_recalcular_total()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
    v_venta_id int;
begin
    if tg_op = 'DELETE' then
        v_venta_id := old.ventas_id;
    else
        v_venta_id := new.ventas_id;
    end if;

    update ventas
    set total = fn_total_venta(v_venta_id)
    where id = v_venta_id;

    return null;
end;
$$;

create trigger trg_recalcular_total
after insert or update or delete on detalle_venta
for each row
execute function tf_recalcular_total();

-- 5.4 Auditar los cambios de precio de los medicamentos
create or replace function tf_auditar_precio()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
    insert into auditoria (tabla, operacion, usuario, detalle)
    values (
        'medicamentos',
        'UPDATE',
        session_user,
        format('Medicamento %s (%s): precio %s -> %s',
               new.idmedicamentos, new.nombre, old.precio, new.precio)
    );

    return new;
end;
$$;

create trigger trg_auditar_precio
after update on medicamentos
for each row
when (old.precio is distinct from new.precio)
execute function tf_auditar_precio();

-- 5.5 Validar datos de medicamentos (precio, stock y nombre)
create or replace function tf_validar_medicamento()
returns trigger
language plpgsql
as $$
begin
    if new.precio <= 0 then
        raise exception 'El precio debe ser mayor que cero (recibido: %)', new.precio;
    end if;

    if new.stock < 0 then
        raise exception 'El stock no puede ser negativo (recibido: %)', new.stock;
    end if;

    new.nombre := trim(new.nombre);
    return new;
end;
$$;

create trigger trg_validar_medicamento
before insert or update on medicamentos
for each row
execute function tf_validar_medicamento();


-- =====================================================
-- 6. ROLES, USUARIOS Y PERMISOS
-- 4 roles x 3 usuarios. Cambia las contraseñas antes de usar
-- en un entorno real.
-- =====================================================

-- 6.1 Roles (sin login)
create role rol_administrador nologin;
create role rol_farmaceutico  nologin;
create role rol_cajero        nologin;
create role rol_auditor       nologin;

-- 6.2 Usuarios (con login), 3 por rol
create user usr_admin1 with password 'Admin1_2026'  in role rol_administrador;
create user usr_admin2 with password 'Admin2_2026'  in role rol_administrador;
create user usr_admin3 with password 'Admin3_2026'  in role rol_administrador;

create user usr_farm1  with password 'Farm1_2026'   in role rol_farmaceutico;
create user usr_farm2  with password 'Farm2_2026'   in role rol_farmaceutico;
create user usr_farm3  with password 'Farm3_2026'   in role rol_farmaceutico;

create user usr_caja1  with password 'Caja1_2026'   in role rol_cajero;
create user usr_caja2  with password 'Caja2_2026'   in role rol_cajero;
create user usr_caja3  with password 'Caja3_2026'   in role rol_cajero;

create user usr_audit1 with password 'Audit1_2026'  in role rol_auditor;
create user usr_audit2 with password 'Audit2_2026'  in role rol_auditor;
create user usr_audit3 with password 'Audit3_2026'  in role rol_auditor;

-- 6.3 Acceso base a la base de datos y al esquema
grant connect on database "Farmacia" to rol_administrador, rol_farmaceutico, rol_cajero, rol_auditor;
grant usage on schema public to rol_administrador, rol_farmaceutico, rol_cajero, rol_auditor;

-- Las columnas identity necesitan permiso sobre sus secuencias para insertar
grant usage, select on all sequences in schema public
    to rol_administrador, rol_farmaceutico, rol_cajero;

-- Solo los roles autorizados pueden ejecutar procedimientos y funciones
revoke execute on all routines in schema public from public;

-- 6.4 Administrador: control total
grant all privileges on all tables in schema public to rol_administrador;
grant execute on all routines in schema public to rol_administrador;

-- 6.5 Farmacéutico: gestiona medicamentos e inventario
grant select, insert, update on medicamentos to rol_farmaceutico;
grant select on proveedores, cliente, ventas, detalle_venta to rol_farmaceutico;
grant select on v_inventario_medicamentos, v_medicamentos_mas_vendidos, v_detalle_ventas
    to rol_farmaceutico;
grant execute on procedure sp_reponer_stock(int, int) to rol_farmaceutico;
grant execute on function fn_total_venta(int) to rol_farmaceutico;

-- 6.6 Cajero: registra clientes y ventas
grant select, insert on cliente, ventas, detalle_venta to rol_cajero;
grant select on medicamentos to rol_cajero;
grant select on v_resumen_ventas, v_inventario_medicamentos to rol_cajero;
grant execute on procedure sp_registrar_cliente(varchar, varchar, varchar) to rol_cajero;
grant execute on procedure sp_crear_venta(int, int, int) to rol_cajero;
grant execute on procedure sp_agregar_detalle_venta(int, int, int) to rol_cajero;
grant execute on function fn_total_venta(int), fn_total_gastado_cliente(int) to rol_cajero;

-- 6.7 Auditor: solo lectura de todo
grant select on all tables in schema public to rol_auditor;
grant execute on function fn_total_venta(int), fn_total_gastado_cliente(int) to rol_auditor;
