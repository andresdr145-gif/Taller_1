-- =====================================================
-- TABLAS
-- =====================================================

create table cliente (
    id         int generated always as identity primary key,
    nombre     varchar(45) not null,
    telefono   varchar(45),
    direccion  varchar(45)
);

create table empleados (
    id      int generated always as identity primary key,
    nombre  varchar(45) not null,
    cargo   varchar(45)
);

create table proveedores (
    id         int generated always as identity primary key,
    nombre     varchar(45) not null,
    telefono   varchar(45),
    direccion  varchar(45)
);

create table medicamentos (
    idmedicamentos  int generated always as identity primary key,
    nombre          varchar(45) not null,
    precio          decimal(10,2) not null,
    stock           int not null default 0,
    proveedores_id  int not null,
    constraint fk_medicamentos_proveedores
        foreign key (proveedores_id) references proveedores (id)
        on update cascade on delete no action
);

create table ventas (
    id            int generated always as identity primary key,
    fecha         date not null,
    total         decimal(10,2) not null default 0,
    cliente_id    int not null,
    empleados_id  int not null,
    constraint fk_ventas_cliente
        foreign key (cliente_id) references cliente (id)
        on update cascade on delete no action,
    constraint fk_ventas_empleados
        foreign key (empleados_id) references empleados (id)
        on update cascade on delete no action
);

create table detalle_venta (
    ventas_id                    int not null,
    medicamentos_idmedicamentos  int not null,
    cantidad                     int not null,
    precio_unitario              decimal(10,2) not null,
    primary key (ventas_id, medicamentos_idmedicamentos),
    constraint fk_detalle_ventas
        foreign key (ventas_id) references ventas (id)
        on update cascade on delete cascade,
    constraint fk_detalle_medicamentos
        foreign key (medicamentos_idmedicamentos) references medicamentos (idmedicamentos)
        on update cascade on delete restrict
);

-- =====================================================
-- DATOS DE PRUEBA
-- =====================================================

insert into cliente (nombre, telefono, direccion) values
('María Pérez',  '0991234567', 'Av. Amazonas y Colón'),
('Juan Torres',  '0987654321', 'Calle Bolívar 123'),
('Ana Salazar',  '0976543210', 'Sector La Mariscal');

insert into empleados (nombre, cargo) values
('Carlos Vega',  'Cajero'),
('Lucía Mora',   'Farmacéutica');

insert into proveedores (nombre, telefono, direccion) values
('Laboratorios Quito',  '022345678', 'Av. 10 de Agosto'),
('Distribuidora Salud', '022456789', 'Av. Naciones Unidas');

insert into medicamentos (nombre, precio, stock, proveedores_id) values
('Paracetamol 500mg', 0.50, 200, 1),
('Ibuprofeno 400mg',  0.75, 150, 1),
('Amoxicilina 500mg', 1.20, 100, 2),
('Loratadina 10mg',   0.60,  80, 2);

insert into ventas (fecha, total, cliente_id, empleados_id) values
('2026-11-10', 2.25, 1, 1),
('2026-11-12', 3.00, 2, 2);

insert into detalle_venta (ventas_id, medicamentos_idmedicamentos, cantidad, precio_unitario) values
(1, 1, 3, 0.50),
(1, 2, 1, 0.75),
(2, 3, 2, 1.20),
(2, 4, 1, 0.60);

-- =====================================================
-- CONSULTA DE EJEMPLO: detalle completo de cada venta
-- =====================================================

select v.id as venta, v.fecha, c.nombre as cliente, e.nombre as empleado,
       m.nombre as medicamento, d.cantidad, d.precio_unitario,
       (d.cantidad * d.precio_unitario) as subtotal
from ventas v
join cliente c        on c.id = v.cliente_id
join empleados e      on e.id = v.empleados_id
join detalle_venta d  on d.ventas_id = v.id
join medicamentos m   on m.idmedicamentos = d.medicamentos_idmedicamentos
order by v.id;