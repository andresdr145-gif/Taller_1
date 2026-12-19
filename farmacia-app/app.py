"""
Aplicación de consola para la base de datos Farmacia (PostgreSQL).

Usa los objetos creados en la base: vistas, procedimientos almacenados y
triggers. La opción 9 ejecuta una demostración automática del funcionamiento
de los triggers.

Configuración: copia .env.example a .env y completa tus datos.
"""

import os
import sys

import psycopg2
from dotenv import load_dotenv


# ---------------------------------------------------------------- conexión
def conectar():
    load_dotenv()
    conn = psycopg2.connect(
        host=os.getenv("DB_HOST", "localhost"),
        port=os.getenv("DB_PORT", "5432"),
        dbname=os.getenv("DB_NAME", "Farmacia"),
        user=os.getenv("DB_USER", "postgres"),
        password=os.getenv("DB_PASSWORD", ""),
    )
    conn.autocommit = True  # cada sentencia es su propia transacción
    return conn


# ---------------------------------------------------------------- utilidades
def mensaje_error(e):
    """Devuelve solo el mensaje limpio que genera PostgreSQL / el trigger."""
    try:
        return e.diag.message_primary or str(e).strip()
    except AttributeError:
        return str(e).strip()


def imprimir_tabla(columnas, filas):
    if not filas:
        print("  (sin resultados)")
        return
    filas = [[("" if v is None else str(v)) for v in f] for f in filas]
    anchos = [max(len(str(c)), *(len(f[i]) for f in filas)) for i, c in enumerate(columnas)]
    linea = "  " + " | ".join(str(c).ljust(anchos[i]) for i, c in enumerate(columnas))
    print(linea)
    print("  " + "-+-".join("-" * a for a in anchos))
    for f in filas:
        print("  " + " | ".join(f[i].ljust(anchos[i]) for i in range(len(columnas))))


def consultar(cur, sql, params=None):
    cur.execute(sql, params)
    columnas = [d[0] for d in cur.description]
    return columnas, cur.fetchall()


def mostrar(cur, sql, params=None):
    columnas, filas = consultar(cur, sql, params)
    imprimir_tabla(columnas, filas)


def pedir_entero(texto):
    while True:
        valor = input(texto).strip()
        try:
            return int(valor)
        except ValueError:
            print("  Ingresa un número entero.")


def pedir_decimal(texto):
    while True:
        valor = input(texto).strip().replace(",", ".")
        try:
            return float(valor)
        except ValueError:
            print("  Ingresa un número válido.")


def intentar(funcion, cur):
    """Ejecuta una opción mostrando los errores de la base (triggers, permisos...)."""
    try:
        funcion(cur)
    except psycopg2.Error as e:
        print(f"\n  [Error de la base de datos] {mensaje_error(e)}")


# ---------------------------------------------------------------- opciones
def ver_inventario(cur):
    print("\nINVENTARIO (vista v_inventario_medicamentos)")
    mostrar(cur, "select * from v_inventario_medicamentos order by idmedicamentos")


def registrar_cliente(cur):
    print("\nREGISTRAR CLIENTE (sp_registrar_cliente)")
    nombre = input("  Nombre: ").strip()
    telefono = input("  Teléfono: ").strip() or None
    direccion = input("  Dirección: ").strip() or None
    cur.execute("call sp_registrar_cliente(%s, %s, %s)", (nombre, telefono, direccion))
    print("  Cliente registrado.")
    mostrar(cur, "select * from cliente order by id")


def registrar_venta(cur):
    print("\nREGISTRAR VENTA (sp_crear_venta + sp_agregar_detalle_venta)")
    print("\n  Clientes:")
    mostrar(cur, "select id, nombre from cliente order by id")
    print("\n  Empleados:")
    mostrar(cur, "select id, nombre, cargo from empleados order by id")
    cliente = pedir_entero("\n  ID del cliente: ")
    empleado = pedir_entero("  ID del empleado: ")

    cur.execute("call sp_crear_venta(%s, %s, %s)", (cliente, empleado, None))
    venta_id = cur.fetchone()[0]
    print(f"\n  Venta creada con número {venta_id}.")

    print("\n  Medicamentos disponibles:")
    mostrar(cur, "select idmedicamentos, medicamento, precio, stock from v_inventario_medicamentos order by 1")
    print("\n  Agrega medicamentos a la venta (deja el ID vacío para terminar).")
    while True:
        valor = input("  ID del medicamento: ").strip()
        if valor == "":
            break
        try:
            med = int(valor)
        except ValueError:
            print("  Ingresa un número entero.")
            continue
        cantidad = pedir_entero("  Cantidad: ")
        try:
            cur.execute("call sp_agregar_detalle_venta(%s, %s, %s)", (venta_id, med, cantidad))
            print("  Agregado.")
        except psycopg2.Error as e:
            print(f"  [Rechazado por la base de datos] {mensaje_error(e)}")

    print("\n  Resumen de la venta (el total lo calculó un trigger):")
    mostrar(cur, "select * from v_detalle_ventas where venta = %s", (venta_id,))
    mostrar(cur, "select venta, fecha, cliente, empleado, items, unidades, total "
                 "from v_resumen_ventas where venta = %s", (venta_id,))


def ver_ventas(cur):
    print("\nVENTAS (vista v_resumen_ventas)")
    mostrar(cur, "select * from v_resumen_ventas order by venta")


def reponer_stock(cur):
    print("\nREPONER STOCK (sp_reponer_stock)")
    mostrar(cur, "select idmedicamentos, medicamento, stock from v_inventario_medicamentos order by 1")
    med = pedir_entero("\n  ID del medicamento: ")
    cantidad = pedir_entero("  Cantidad a reponer: ")
    cur.execute("call sp_reponer_stock(%s, %s)", (med, cantidad))
    print("  Stock actualizado.")
    mostrar(cur, "select idmedicamentos, medicamento, stock from v_inventario_medicamentos "
                 "where idmedicamentos = %s", (med,))


def cambiar_precio(cur):
    print("\nCAMBIAR PRECIO (triggers trg_validar_medicamento y trg_auditar_precio)")
    mostrar(cur, "select idmedicamentos, nombre, precio from medicamentos order by 1")
    med = pedir_entero("\n  ID del medicamento: ")
    precio = pedir_decimal("  Nuevo precio: ")
    cur.execute("update medicamentos set precio = %s where idmedicamentos = %s", (precio, med))
    if cur.rowcount == 0:
        print("  No existe ese medicamento.")
        return
    print("  Precio actualizado. Revisa la auditoría (opción 7).")


def ver_auditoria(cur):
    print("\nAUDITORÍA (últimos 10 registros)")
    mostrar(cur, "select id, fecha, usuario, detalle from auditoria order by id desc limit 10")


def anular_venta(cur):
    print("\nANULAR VENTA (sp_anular_venta; el trigger devuelve el stock)")
    mostrar(cur, "select * from v_resumen_ventas order by venta")
    venta = pedir_entero("\n  Número de la venta a anular: ")
    cur.execute("call sp_anular_venta(%s)", (venta,))
    print("  Venta anulada. Revisa el inventario (opción 1).")


def intentar_rechazo(cur, descripcion, sql, params=None):
    try:
        cur.execute(sql, params)
        print(f"  [!] {descripcion}: se ejecutó (no se esperaba)")
    except psycopg2.Error as e:
        print(f"  [OK] {descripcion} -> rechazado: {mensaje_error(e)}")


def stock_de(cur, med):
    return consultar(cur, "select nombre, stock from medicamentos where idmedicamentos = %s", (med,))[1][0]


def demo_triggers(cur):
    print("\nDEMOSTRACIÓN AUTOMÁTICA DE TRIGGERS")
    print("\n1) Estado inicial")
    print("   Paracetamol:", stock_de(cur, 1))
    print("   Loratadina :", stock_de(cur, 4))

    print("\n2) Se crea una venta y se agregan productos (trg_validar_stock, "
          "trg_actualizar_stock, trg_recalcular_total)")
    cur.execute("call sp_crear_venta(%s, %s, %s)", (1, 1, None))
    venta_id = cur.fetchone()[0]
    cur.execute("call sp_agregar_detalle_venta(%s, %s, %s)", (venta_id, 1, 10))
    cur.execute("call sp_agregar_detalle_venta(%s, %s, %s)", (venta_id, 4, 5))
    print(f"   Venta {venta_id}: se vendieron 10 Paracetamol y 5 Loratadina")
    print("   Paracetamol:", stock_de(cur, 1))
    print("   Loratadina :", stock_de(cur, 4))
    total = consultar(cur, "select total from ventas where id = %s", (venta_id,))[1][0][0]
    print(f"   Total de la venta (calculado por el trigger): {total}")

    print("\n3) Venta con stock insuficiente (trg_validar_stock)")
    intentar_rechazo(cur, "Vender 99999 unidades",
                     "call sp_agregar_detalle_venta(%s, %s, %s)", (venta_id, 2, 99999))

    print("\n4) Cambio de precio (trg_auditar_precio)")
    cur.execute("update medicamentos set precio = precio + 0.05 where idmedicamentos = 1")
    mostrar(cur, "select fecha, usuario, detalle from auditoria order by id desc limit 1")
    cur.execute("update medicamentos set precio = precio - 0.05 where idmedicamentos = 1")

    print("\n5) Datos inválidos (trg_validar_medicamento)")
    intentar_rechazo(cur, "Precio negativo",
                     "update medicamentos set precio = -5 where idmedicamentos = 1")
    intentar_rechazo(cur, "Stock negativo",
                     "update medicamentos set stock = -1 where idmedicamentos = 1")

    print("\n6) Se anula la venta y el stock se devuelve (trg_actualizar_stock)")
    cur.execute("call sp_anular_venta(%s)", (venta_id,))
    print("   Paracetamol:", stock_de(cur, 1))
    print("   Loratadina :", stock_de(cur, 4))
    print("\nDemostración finalizada.")


# ---------------------------------------------------------------- menú
OPCIONES = {
    "1": ("Ver inventario", ver_inventario),
    "2": ("Registrar cliente", registrar_cliente),
    "3": ("Registrar venta", registrar_venta),
    "4": ("Ver ventas", ver_ventas),
    "5": ("Reponer stock", reponer_stock),
    "6": ("Cambiar precio de un medicamento", cambiar_precio),
    "7": ("Ver auditoría de precios", ver_auditoria),
    "8": ("Anular una venta", anular_venta),
    "9": ("Demostración automática de triggers", demo_triggers),
}


def main():
    try:
        conn = conectar()
    except psycopg2.Error as e:
        print(f"No se pudo conectar a la base de datos: {mensaje_error(e)}")
        print("Revisa los datos del archivo .env (usuario, contraseña y nombre de la base).")
        sys.exit(1)

    cur = conn.cursor()
    usuario = consultar(cur, "select current_user")[1][0][0]
    print("=" * 50)
    print("  FARMACIA - Sistema de gestión")
    print(f"  Conectado como: {usuario}")
    print("=" * 50)

    while True:
        print("\nMENÚ")
        for clave, (texto, _) in OPCIONES.items():
            print(f"  {clave}. {texto}")
        print("  0. Salir")
        opcion = input("\nElige una opción: ").strip()
        if opcion == "0":
            break
        if opcion in OPCIONES:
            intentar(OPCIONES[opcion][1], cur)
        else:
            print("  Opción no válida.")

    cur.close()
    conn.close()
    print("Hasta luego.")


if __name__ == "__main__":
    main()
