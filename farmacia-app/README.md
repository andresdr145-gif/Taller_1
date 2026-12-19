# Farmacia - Base de datos PostgreSQL y aplicación

Aplicación de consola en Python que se conecta a la base de datos **Farmacia**
(PostgreSQL) y usa sus vistas, procedimientos almacenados y triggers.

## Contenido

| Archivo | Descripción |
|---|---|
| `sql/01_tablas_y_datos.sql` | Creación de las tablas y datos de prueba |
| `sql/02_objetos.sql` | Índices, funciones, vistas, procedimientos, triggers, roles y usuarios |
| `sql/03_pruebas.sql` | Pruebas de los objetos desde pgAdmin |
| `app.py` | Aplicación de consola |

## Cómo ejecutarlo

1. En pgAdmin, crea la base de datos (el nombre lleva comillas por la mayúscula):
   ```sql
   create database "Farmacia";
   ```
2. Abre el Query Tool sobre `Farmacia` y ejecuta, en orden,
   `sql/01_tablas_y_datos.sql` y `sql/02_objetos.sql`.
3. Instala las dependencias de la aplicación:
   ```bash
   pip install -r requirements.txt
   ```
4. Copia `.env.example` como `.env` y escribe tu contraseña de PostgreSQL.
5. Inicia la aplicación:
   ```bash
   python app.py
   ```

## Funciones de la aplicación

1. Ver inventario (vista `v_inventario_medicamentos`)
2. Registrar cliente (`sp_registrar_cliente`)
3. Registrar venta (`sp_crear_venta` y `sp_agregar_detalle_venta`)
4. Ver ventas (vista `v_resumen_ventas`)
5. Reponer stock (`sp_reponer_stock`)
6. Cambiar el precio de un medicamento (triggers de validación y auditoría)
7. Ver la auditoría de precios
8. Anular una venta (`sp_anular_venta`)
9. Demostración automática del funcionamiento de los triggers

## Probar los permisos de los roles

En `.env` cambia `DB_USER` y `DB_PASSWORD` por los de un usuario creado en
`02_objetos.sql` (por ejemplo `usr_caja1` / `Caja1_2026`) y vuelve a ejecutar
la aplicación: las operaciones que su rol no permite serán rechazadas.
