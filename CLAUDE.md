# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Idioma

Responder siempre en español al usuario. Los identificadores de código, comandos y nombres técnicos se mantienen como están.

## Estado del proyecto

Prototipo de la app de medición para iPad (fase 2 del documento `Proyecto Optica medicion.docx`), todavía sin backend.
`IMG_2383.PNG` e `IMG_2384.PNG` son capturas de la app de terceros que se quiere reemplazar y sirven de referencia
funcional. No hay que copiar su marca ni sus textos.

El equipo de destino es el iPad Pro 11" de 4.ª gen. (iPad14,3, chip M2), con cámara frontal TrueDepth y cámara
trasera con LiDAR.
**El código se edita en una Mac propia** (Apple Silicon, con Xcode) desde el 16-12-2026; antes se editaba en Windows.
Antes de hacer push hay que pasar las pruebas de `MedicionCore` y comprobar en local que la app compila, en vez de
esperar al resultado de Xcode Cloud.

**Compilación y distribución con Xcode Cloud** (desde el 07-12-2026): cada push a `main` lanza el workflow
«Default». Ese workflow ejecuta `ci_scripts/ci_post_clone.sh`, que instala XcodeGen, genera el `.xcodeproj` y fija
`CURRENT_PROJECT_VERSION` a `CI_BUILD_NUMBER`. Después archiva la app y la envía a TestFlight (Internal Testing).
El 08-12-2026 se probó por primera vez en el iPad real y funcionó. No hay dispositivos registrados en el portal,
así que no hay distribución ad hoc. Para depurar en el iPad con Xcode (por cable) hay que iniciar sesión en Xcode
con la cuenta de Apple Developer y activar el modo de desarrollador en el iPad. El equipo de firma ya está en
`project.yml` (`DEVELOPMENT_TEAM`).

## Comandos

```bash
# Pruebas del núcleo de cálculo
cd MedicionCore && swift test
swift test --filter CalculadoraMedicionTests/testProgresivoConFotoDeCercaReproduceLaCaptura   # una sola prueba

# Generar el proyecto de Xcode (no se versiona) y abrirlo. Requiere XcodeGen: brew install xcodegen
# Repetirlo al añadir, mover o borrar archivos, o al cambiar project.yml
xcodegen generate && open OpticaMedicion.xcodeproj

# Comprobar que la app compila, sin firmarla (requiere la plataforma iOS: xcodebuild -downloadPlatform iOS)
xcodebuild -project OpticaMedicion.xcodeproj -scheme OpticaApp -destination 'generic/platform=iOS' \
  CODE_SIGNING_ALLOWED=NO build
```

Para llevar un cambio al iPad: commit y push a `main`; Xcode Cloud compila y el build aparece en TestFlight a los
pocos minutos. No hay que subir el número de build a mano.

La captura solo funciona en el iPad real, porque el simulador no tiene TrueDepth ni LiDAR.

## Arquitectura

- `MedicionCore/` es un paquete Swift **sin frameworks de Apple**. Contiene los modelos (`MarcasImagen`, `Aro`,
  `ParOjos`, `ParametrosMedicion`, `DatosSensor`), las fórmulas (`Geometria`, `CalculadoraMedicion`), la validación
  de captura y el análisis de luminancia (refinado de pupila y reflejo corneal). Toda lógica de medición nueva va
  aquí, con pruebas.
- `OpticaApp/` es la app SwiftUI solo para iPad, en horizontal y en vertical. Usa SwiftData para el
  almacenamiento local. Arranca en `InicioView`, un menú con tres secciones (`SeccionInicio`): Medición
  (`MedicionesView`, la lista de mediciones), Try On y Monturas. Las dos últimas son pantallas provisionales
  (`TryOnView`, `MonturasView`) para fases posteriores. La app va siempre en tema claro
  (`.preferredColorScheme(.light)` en la raíz), también en el asistente de marcas.
- **Marcas**: Grupo Ópticas GLD tiene 3 marcas (`Marca`, en `OpticaApp/Marca/`): Ópticas Dr. Max, Combo Óptica
  y una tercera aún sin definir (`marca3`). La marca activa se elige en `AjustesView`, se guarda con
  `@AppStorage(Marca.claveAlmacen)` y define el logo (`LogoMarca`, imagen `Logo-<rawValue>`) y los colores
  (principal para `tint`, secundario para degradados). El icono de la app es único para todas las marcas (GLD).
  Los logos actuales son provisionales, hechos con texto: hay que sustituirlos por los oficiales. **A futuro** las
  marcas, logos y colores serán parametrizables desde la base de datos que la app compartirá con el sistema
  principal; el `enum Marca` es una solución temporal hasta entonces.
- **Sesiones** (`TipoSesion`): lejos, cerca o progresivo (lejos + cerca). Cada una define qué fotos (`TipoFoto`)
  se toman y en qué orden:
  - La foto de **lejos** se toma con el iPad en horizontal o en vertical (el óptico elige), sin inclinarlo y con
    la cámara a la altura de los ojos. Por defecto se usa la **cámara trasera** (lo pidió la dirección el
    11-12-2026: es más cómoda, sobre todo con niños). En `AjustesView` se puede volver a la frontal
    (`@AppStorage(CapturaController.claveCamaraLejos)`), y se usa la frontal si no hay LiDAR.
  - La de **cerca** se toma siempre con la frontal: el iPad en vertical, sostenido por el cliente como para leer,
    mirando el punto junto a la cámara.
  - Con foto de cerca, la DNP y la altura de cerca se **miden**, el inset es DNP lejos − DNP cerca y la
    distancia de lectura es la profundidad TrueDepth del plano de la montura.
  - Sin foto de cerca, los valores de cerca se **estiman** desde la de lejos (inset geométrico y corredor),
    salvo en monofocales.
- El flujo es:
  1. `CapturaView` recorre los pasos de la sesión y exige la orientación correcta en cada uno. Muestra una guía
     de encuadre (recuadro con la línea de los ojos, verde cuando los ojos de ARKit proyectados caen sobre ella).
     El botón de captura va a los dos lados, a media altura: el iPad pesa y así se sujeta con más estabilidad
     (pruebas del 18-12-2026; antes estuvo en la parte baja). Al pulsarlo hay una cuenta atrás de 3 s, que se
     muestra bajo el punto «Mire aquí» junto a la cámara (`LadoCamara`). El flash se enciende al llegar al 2
     (`CapturaView.cuentaEncendidoFlash`) y se apaga tras el disparo, al final del 1. Con la frontal es la pantalla
     en blanco con el brillo al máximo, en anillo (`DestelloAnillo`): la zona de la guía queda libre para que el
     cliente se siga viendo y no aparte la mirada; el punto, la cuenta y los botones quedan por encima.
     **Asistente de captura** (desde el 18-12-2026): con la cabeza inclinada hacia arriba o abajo
     (`cabezaInclinada`) o ladeada (`cabezaLadeada`, línea entre los ojos en pantalla a más de
     `ValidadorCaptura.maxRollGrados`) el botón se desactiva y la cuenta atrás se cancela (`AvisoCaptura.bloqueaCaptura`);
     el giro y la distancia solo avisan. La foto de cerca se toma a 40–50 cm (`rangoDistanciaMM`, desde el
     19-12-2026; antes 25–50 dejaba tomarla demasiado cerca). Su guía es un óvalo (`ZonaGuia`) del tamaño de una cara
     (`anchoCaraMM`) a 45 cm, calculado con `CapturaController.escalaPantalla` (separación de los ojos en pantalla y
     en 3D de ARKit): así coincide con el aviso de distancia de TrueDepth. Solo se pone verde cuando todo está bien,
     como el botón. La voz
     (`VozAsistente`, es-MX, desactivable en Ajustes, con «Probar la voz»; usa la categoría de audio `.playback`
     para sonar aunque el iPad esté en silencio) habla al cliente de usted: en todas las fotos avisa de la
     inclinación y en la de cerca, además, de la distancia y del encuadre en el óvalo. Qué decir y cuándo lo decide
     `GuiaVoz` en `MedicionCore` (la indicación debe mantenerse 0,8 s, se repite cada 4 s y al corregirse dice «Muy
     bien, no se mueva»).
  2. `CapturaController` usa ARKit y CoreMotion, valida la pose y la luz con límites distintos para lejos y
     cerca, y copia el frame en un `CapturaCruda`. Con la frontal usa `ARFaceTrackingConfiguration`. Con la trasera
     usa `ARWorldTrackingConfiguration` con `sceneDepth`/`smoothedSceneDepth` (LiDAR), a 4K si se puede; si la
     sesión 4K falla, la relanza con el formato por defecto. ARKit no sigue caras con la trasera, así que la
     vista previa detecta la cara con Vision (`AnalisisVistaPrevia`) unas diez veces por segundo. En progresivos
     la sesión cambia de cámara entre la foto de lejos y la de cerca (`preparar(foto:preferenciaLejos:)`).
     Con la trasera no hay punto «Mire aquí»: el cliente mira el objetivo y la cuenta atrás sale grande en el
     centro, para el óptico. Su flash es la linterna LED (`CapturaController.linterna`, mediante
     `configurableCaptureDeviceForPrimaryCamera`), con el mismo momento de encendido. Está activada por
     defecto (`@AppStorage("flashTrasera")`).
  3. `ProcesadorCaptura` orienta la imagen y el mapa de profundidad, detecta las pupilas con Vision, las refina
     y genera las marcas iniciales. Busca el borde inferior de los aros
     (`AnalisisLuminancia.bordesInferioresAros`): si lo encuentra, fija ahí la altura inicial. Como en las
     monturas ranuradas (nylon) o al aire no hay borde inferior visible, también clasifica la zona de los ojos
     con `VNClassifyImageRequest` (etiquetas de gafas, umbral provisional `umbralGafas`). Si ninguna de las dos
     señales da positivo, marca `monturaDetectada = false` y la captura pregunta si repetir la foto. El resultado es un `FotoProcesada`
     (imagen + `CapturaMedicion`).
  4. `SesionMedicion` (`@Observable`) guarda las imágenes y el `RegistroMedicion`, y recalcula con
     `CalculadoraMedicion.calcular(lejos:cerca:parametros:)` cada vez que cambia algo.
  5. `MedicionView` se abre directamente tras cada captura. Todo cabe sin desplazarse: arriba, la foto elegida
     (lejos o cerca) con `FotoMedicionView`, que ocupa el espacio libre y lleva rótulos encima; debajo,
     `PanelesResultadosView`, compacto para que los cinco paneles quepan en una fila en horizontal. Las opciones
     y el diagnóstico (`OpcionesMedicionView`, «Intercambiar D/I») están en la hoja «Opciones».
     `FotoMedicionView` dibuja estas guías: boxing, cruz de la pupila, eje del puente, cotas de DNP, altura y
     puente con topes, y la línea amarilla del borde del párpado inferior con cruces en los extremos
     (`MarcasImagen.parpado*Y`: la detecta Vision y se ajusta en el paso de pupilas del asistente; no da medidas,
     solo ayuda con los bifocales).
     En la foto de lejos, la cruz roja es el punto de cerca (`puntoCerca`). En progresivos, el círculo amarillo es
     la zona de cerca con la longitud de pasillo elegida (`puntoPasillo`: `corredorMM` bajo la pupila, desplazada
     el inset). El óptico elige el pasillo en el rótulo amarillo del pie de la foto, de forma que la cruz quede
     dentro del círculo; el menú marca el sugerido (`pasilloSugerido`, la altura de lejos menos la de cerca).
     Las marcas se corrigen en `AjusteMarcasView`, un asistente con dos pasos por foto: primero las pupilas
     (retículas) y luego los recuadros boxing de los aros (asas en esquinas y bordes). El arrastre es relativo: la
     marca no salta bajo el dedo, y las pupilas se mueven a media velocidad. Cada arrastre se identifica por
     el punto donde empezó el dedo, porque un gesto cancelado no llama a `onEnded` y hacía saltar la marca. Mientras
     se arrastra una pupila aparece una lupa (`Lupa`, 260 pt y ×3) arriba a la izquierda de la retícula, lejos del dedo. El asistente solo se abre a petición
     del usuario («Ajustar marcas», para la foto que se está viendo). Se muestra en lugar del contenido, no como
     otra presentación. «Repetir foto» abre `CapturaView`
     con `soloFoto` y sustituye esa foto con `SesionMedicion.repetirFoto` (se pierden sus ajustes manuales; al
     guardar se reescribe su JPEG).
- `RegistroMedicion` guarda los datos de entrada: cliente, identificación, observaciones (`notas`; en la
  interfaz «Observaciones» desde el 19-12-2026) y lectura del pupilómetro (`LecturaPupilometro`: DNP y altura de
  lejos y cerca por ojo; las tres últimas opcionales para leer JSON antiguos), el tipo de sesión, los parámetros y
  una `CapturaMedicion` por foto (marcas, focal, mapa de profundidad y pose). No guarda los resultados, que siempre
  se recalculan. Se guarda como JSON dentro de `MedicionGuardada`, junto con un JPEG por foto; nombre,
  identificación y observaciones se copian también como campos de `MedicionGuardada` para la lista.
  Las fotos adjuntas (receta, montura, ticket…) son `AdjuntoMedicion` (JPEG de hasta 2048 px, relación en cascada
  `MedicionGuardada.adjuntos`). En la sesión van como `AdjuntoSesion` y se sincronizan al guardar. Se editan en
  `DatosMedicionView` (botón «Guardar»), junto con el cliente, el pupilómetro (comparado con la app: app −
  pupilómetro) y las observaciones; se añaden desde la cámara o desde Fotos (`PhotosPicker`). Los campos nuevos de `MedicionGuardada` deben llevar valor por
  defecto para que SwiftData migre solo.
- `MedicionesView` agrupa las sesiones por día y filtra por fecha (hoy, 7 días, mes, entre fechas) y por
  nombre o identificación (`.searchable` con `searchScopes`; en la identificación se ignoran puntos y guiones).
  «Exportar CSV» exporta lo que se ve con `ExportacionCSV`: resultados recalculados más datos de sensores por
  foto, con `;`, coma decimal y BOM UTF-8 para Excel en español.

## Convenciones geométricas (importantes)

- Las coordenadas están en píxeles de la **imagen orientada**: vertical, **sin espejo**, con origen arriba a la
  izquierda. El ojo derecho del cliente queda a la izquierda de la imagen. Se obtiene con `displayTransform` de
  ARKit más, **solo con la frontal**, un reflejo horizontal cuando su determinante es positivo: sin él la imagen
  salía en espejo (validado en el iPad el 08-12-2026 con un texto y con la mano tapando el ojo derecho). La trasera
  no sale en espejo, así que no se refleja (pendiente de validar igual). El mapa de profundidad se reorienta con
  la misma transformación; con el LiDAR se descartan los píxeles de confianza baja.
- Escala: `mmPorPx = profundidad del plano de la montura / focal`. La profundidad del plano es la mediana de los
  ocho bordes de los aros; la de cada borde, la mediana de TrueDepth en cinco puntos de su tramo central
  (`profundidadBorde`). Se probó el percentil 20 y atrapaba nariz y cejas (centro de rotación 38–47 mm). Sin
  mapa, centros de ojo de ARKit menos 25 mm. Con monturas metálicas finas el aro es más estrecho que la
  resolución de TrueDepth: la curva y la inclinación medidas se descartan por encima de 20°
  (`CalculadoraMedicion.curvaMedida` / `anguloPantoscopicoMedido`).
- **Calibración con el A de la patilla** (`ParametrosMedicion.anchoAroConocidoMM`): si se indica, la escala de
  cada foto es A / ancho medio de los recuadros (con el coseno del giro) y la profundidad del plano se recalcula
  con la misma focal (`CalculadoraMedicion.calibrar`). Las vistas deben usar `SesionMedicion.mmPorPx(_:)`, que
  aplica esa calibración, y no `CapturaMedicion.mmPorPx`. Sirve sobre todo con la trasera, cuyo LiDAR puede
  errar unos milímetros a 50 cm (1–2 % en todas las medidas).
- **Cámara trasera**: sin seguimiento facial no hay centros de ojo. El centro de rotación y la distancia de
  vértice salen de la foto de cerca si existe (`CalculadoraMedicion.sensorCentroRotacion`) y, si no, el vértice
  es el de por defecto. El giro de cabeza sale de Vision (`VNDetectFaceRectanglesRequest` revisión 3); de Vision se
  toma solo la magnitud y el signo se deduce de hacia qué ojo se desplaza la nariz (`ProcesadorCaptura.yawConSigno`).
  El ángulo de la cámara trasera es `asin(g.z)`, porque su eje es el −z del dispositivo.
- **Foto de lejos**: la montura se mide en su plano, pero las pupilas están `vértice + 3 mm` más atrás y miran la
  cámara (a ~40 cm), no el infinito. Las coordenadas de pupila respecto al centro óptico (centro de la imagen) se
  multiplican por `Geometria.factorPupilaLejos` (plano de la pupila × convergencia, cada parte desactivable en
  `ParametrosMedicion`). Sin esto la distancia pupilar salía un 5–8 % corta y el inset negativo (prueba del
  08-12-2026 frente a la app actual). En la foto de cerca no se aplica: ahí importa por dónde cruza la mirada la
  lente, que está en el plano de la montura.
- DNP se mide del centro del puente (punto medio de los bordes nasales) a la pupila. Altura se mide de la pupila al
  borde inferior del aro. Cuando no hay foto de cerca, el inset se estima como `DNP·CRO/(lectura+CRO)`.
- En la foto de cerca el cliente mira a la cámara: pupila, punto de cruce en la lente y cámara quedan alineados.
  Por eso ahí no se corrige el paralaje por giro de cabeza, solo el escorzo (coseno). El ángulo pantoscópico
  solo se toma de la foto de lejos.
- El ángulo pantoscópico es la inclinación del marco medida con profundidad más la inclinación de la cámara
  (gravedad, `-g.z`). La distancia de vértice es el centro de rotación (centro del ojo ARKit − profundidad del aro de ese ojo, para
  que el giro de cabeza no lo descompense) menos 13,5 mm.
- Giro de cabeza (`yawCabezaGrados`): positivo hacia la derecha del cliente. Al girar, la montura se desplaza en
  la imagen hacia ese ojo y su DNP se acorta. Como el cliente sigue mirando la cámara, la pupila se ve donde su
  centro de rotación, así que el paralaje usa la distancia montura→centro de rotación (vértice + 13,5), no
  montura→pupila. Signo validado en el iPad el 08-12-2026 (giro de 4,4° a la derecha: sin corregir D 27,2 /
  I 30,2; con la cabeza recta D ≈ I).
- Las mediciones guardadas antes del 08-12-2026 tienen D/I cambiados por el espejo; se corrigen con el botón
  «Intercambiar D/I».

## Términos del dominio

DNP (distancia nasopupilar, monocular), altura de montaje, inset, corredor (progresivos), A/B/P/ED (ancho, alto,
puente y diámetro efectivo de la montura, sistema boxing), distancia de vértice, ángulo pantoscópico, curva (galbo),
centro de rotación del ojo.

## Fases del proyecto

1. Gestión administrativa (clientes, monturas, recetas, historial) con el backend ASP.NET Core + SQL Server + JWT.
2. Captura y medición facial (este prototipo).
3. Adaptación óptica avanzada.
4. Recomendación de monturas y lentes.
5. Prueba virtual de monturas, realidad aumentada y 3D.
