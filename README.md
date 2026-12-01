# 🏎️ Lights Out — F1 Reaction & GP Multiplayer

Aplicación móvil desarrollada en **Flutter** y **Firebase** que simula el semáforo oficial de largada de la Fórmula 1, combinando pruebas de reflejos en milisegundos con un **Modo GP** de carreras 2D en tiempo real.

## ✨ Características Principales
* **Autenticación Segura:** Registro e inicio de sesión con validación de credenciales y persistencia mediante **Firebase Authentication**.
* **Semáforo F1 en Milisegundos:** Secuencia de 5 luces rojas con apagado aleatorio, detección de salida en falso (*jump start*) y registro de récord personal.
* **Top 10 Global:** Tabla de clasificación sincronizada en vivo con **Cloud Firestore**.
* **Modo GP (Pista 2D):** Minijuego arcade de 3 carriles optimizado con `CustomPainter`, obstáculos, zonas de impulso **DRS**, vibración háptica y personalización de monoplaza (color y número).
* **Salas Multijugador (`rooms`):** Creación y unión a salas mediante códigos de 4 letras, arranque sincronizado, torre de posiciones en tiempo real (telemetría cada 500 ms) y podio final.
* **Seguridad OWASP:** Reglas de seguridad en Cloud Firestore para validación de tipos, rangos de tiempo y control estricto de propiedad por usuario/anfitrión.

## 🛠️ Tecnologías Utilizadas
* **Frontend:** Flutter (Dart)
* **Backend / BaaS:** Firebase Auth & Cloud Firestore
* **Arquitectura:** Separación por capas (`lib/services/` y `lib/screens/`)

## 📂 Estructura del Proyecto
* `lib/services/`: Lógica de autenticación (`auth_service.dart`), récords (`score_service.dart`) y salas (`room_service.dart`).
* `lib/screens/`: Pantallas de acceso, semáforo principal, tabla global, lobby multijugador y motor de carrera 2D (`race_screen.dart`).
