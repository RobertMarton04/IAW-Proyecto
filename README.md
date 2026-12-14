# README

## Guia paso a paso

#### 1.Iniciar el laboratorio y abrir la consola de AWS: En tu curso de Canvas (AWS Academy), entra al módulo Learner Lab y haz clic en el botón Start Lab en la parte superior. Espera a que el indicador junto a "AWS" pase de rojo a verde y haz clic sobre AWS para abrir la consola en una pestaña nueva.Verification: La consola de administración de AWS se abre mostrando la barra superior y el selector de región (asegúrate de estar en N. Virginia / us-east-1 u Oregon / us-west-2, que son las regiones habilitadas por defecto en Academy).
![aws](./imagenes/aws.png)

---

#### 2.Acceder al asistente de lanzamiento de EC2: En el buscador superior de la consola escribe EC2 y selecciona el servicio. En el panel principal de EC2, haz clic en el botón naranja Launch instance (Lanzar instancia). Se abre el formulario "Launch an instance".

![lanzar instancia](./imagenes/lanzar_instancia.png)
---

#### 3.Configurar nombre y sistema operativo (AMI): Asigna un nombre descriptivo en Name (ej. Servidor-Publico). Selecciona Ubuntu (Ubuntu Server 24.04 LTS), asegurándote de que tenga la etiqueta Free tier eligible. La imagen seleccionada muestra arquitectura de 64 bits (x86) y etiqueta de capa gratuita.

![crear maquina tipo ubuntu](./imagenes/Ubuntu.png)
---

#### 4.Seleccionar tipo de instancia y crear par de claves: En Instance type, deja seleccionado t3.micro. En Key pair (login), haz clic en Create new key pair, dale un nombre, deja el formato en .pem (para SSH en Linux/Mac o Windows moderno) y haz clic en Create key pair para descargar el archivo. El archivo .pem se descarga en tu ordenador y su nombre queda seleccionado en el desplegable de Key pair.

![crear claves](./imagenes/crearclave.png)

---

#### 5.Configurar red pública y Grupo de Seguridad:2 min.En la sección Network settings, Lo dejamos por defecto

---

#### 6.Verificar la creación de la instancia. Regresamos al panel de Instancias (Instances) y esperamos unos segundos hasta que el Estado de la instancia (Instance state) cambie de Pendiente (Pending) a En ejecución (Running). A continuación, seleccionamos la instancia y comprobamos en la pestaña inferior Detalles (Details) que tiene asignada una Dirección IPv4 pública (Public IPv4 address).
![verificar que se creo la instancia](./imagenes/instanciacreada.png)

---

### 7.Configurar el Elastic Block Store (EBS). Una vez creada la instancia, nos dirigimos al apartado Volúmenes (Volumes) en el menú izquierdo y seleccionamos el volumen asociado a nuestra máquina. Con él marcado, hacemos clic en Acciones (Actions) y seleccionamos Modificar volumen (Modify volume).

![elastic block store](./imagenes/Elastic_block_store.png)

##### A continuación, introducimos 50 GB en el campo de tamaño y hacemos clic en Modificar (Modify). El sistema solicitará confirmación; volvemos a pulsar Modificar para aplicar los cambios.

![modificar volumen](./imagenes/modificar_el_volumen.png)
##### A continuación, recargamos la página pulsando la tecla F5 y comprobamos que ya aparecen los 50 GB asignados.

![Verificar que el volumen tenga 50gb](./imagenes/volumen_modificado.png)
---
### 8. Conectarse a la instancia mediante SSH 

 ```bash
chmod 400 tu-clave.pem

Iniciar la conexión SSH:

Ejecuta el siguiente comando sustituyendo el nombre de la clave, el usuario (ubuntu para Ubuntu o ec2-user para Amazon Linux) y la IP pública de tu instancia:

ssh -i tu-clave.pem ubuntu@<IP_PUBLICA_DE_TU_EC2>
Nota: Si es la primera vez que te conectas, aparecerá un mensaje preguntando si deseas continuar con la conexión (Are you sure you want to continue connecting?). Escribe yes y pulsa Enter.

Verificación: El prompt de tu terminal cambiará (por ejemplo, a ubuntu@ip-172-31-xx-xx:~$), lo que confirma que ya estás dentro de la instancia EC2 y listo para ejecutar comandos.
```

---

### 9. Desplegar los servicios mediante el script (`.sh`)

##### Una vez dentro de la terminal web de la instancia, ejecuta los siguientes comandos para preparar y lanzar el script de despliegue:

**Actualizar los paquetes del sistema (opcional, recomendado):**
   ```bash
   sudo apt update -y 
  ```
### Transferir el script (.sh) desde la máquina local mediante SCP

Antes de conectarte a la instancia, envía el archivo desde tu ordenador utilizando la clave `.pem` que descargaste al crear la máquina.

**9.1. Abrir una terminal en tu máquina real:**

Abre la terminal (en Linux/macOS) y sitúate en la carpeta donde tienes guardados tanto la clave `.pem` como el archivo `.sh`:
   ```bash
   cd /ruta/de/tu/carpeta
 "ejemplo: cd /downloads"

Ajustar permisos de la clave privada (solo en Linux/macOS):
AWS bloquea la conexión si el archivo .pem tiene permisos demasiado abiertos.

Copiar el archivo .sh a la instancia EC2 con scp:
Ejecuta el siguiente comando sustituyendo los datos por los de tu instancia (recuerda usar el usuario ubuntu):

scp -i tu-clave.pem desplegar.sh ubuntu@<IP_PUBLICA_DE_TU_EC2>:/home/ubuntu/

```

**9.2. En la EC2:**
 ```bash

Comprobar que el archivo se ha subido correctamente:
   Lista el contenido del directorio actual para verificar que el `.sh` está ahí:
  
   ls -l

Asignar permisos de ejecución al script:
Por defecto, los archivos transferidos no tienen permisos para ejecutarse. Concédeselos con:

Bash
chmod +x desplegar.sh
Verificación: Si vuelves a ejecutar ls -l, el nombre del archivo aparecerá en color verde y con las letras rwx en sus permisos.

Ejecutar el script de despliegue:
Lanza el archivo para instalar y levantar todos los servicios (usa sudo si el script instala paquetes del sistema o levanta servicios en puertos privilegiados como el 80 o 443):

sudo ./desplegar.sh

```

---

## ⚠️ Aviso importante: Finalización de la instalación

Una vez desplegados los contenedores o servicios, **la instalación y configuración inicial no están completas**. Para finalizar la puesta en marcha de **Nextcloud**, **PrestaShop** y **Ghost**, es necesario acceder a cada servicio a través del navegador web y completar sus respectivos asistentes:

* **Nextcloud:** Accede a `http://<IP_O_DOMINIO_NEXTCLOUD>` (o `https://`) desde tu navegador para crear la cuenta de administrador y finalizar el despliegue. 

* **PrestaShop:** Accede a `http://<IP_O_DOMINIO_PRESTASHOP>` (o `https://`) desde tu navegador para seguir el asistente de instalación web (idioma, datos de la tienda, base de datos y usuario administrador). Configura la instalacion a tu gusto y a la hora de elegir la base de datos donde instalar pon lo siguiente
![Instala_Prestashop](./imagenes/reInstalacio_prestashop.png)

* **Ghost:** Aunque el servicio arranque por defecto, no viene configurado. Para acceder al panel de administración y crear la cuenta inicial debes entrar expresamente a `http://<IP_O_DOMINIO_GHOST>/ghost` (o `https://<IP_O_DOMINIO_GHOST>/ghost`).

> **Nota:** En el caso de PrestaShop, recuerda eliminar o restringir el acceso a la carpeta `/install` una vez finalizada la configuración si el sistema lo solicita.





