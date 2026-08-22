---
title: "Programación asistida por Inteligencia Artificial Generativa de modelos de proceso para plantas termoeléctricas: el caso del modelo Usoro de 47º orden"
subtitle: "Reporte de experiencia: transcripción, verificación, refactorización orientada a objetos y documentación con Claude"
author: "CENIDET — Centro Nacional de Investigación y Desarrollo Tecnológico (TecNM)"
date: "Agosto de 2026"
keywords: [modelado de procesos, planta termoeléctrica, caldera de domo, simulación dinámica, IA generativa, Claude, MATLAB, programación orientada a objetos]
---

# Programación asistida por Inteligencia Artificial Generativa de modelos de proceso para plantas termoeléctricas: el caso del modelo Usoro de 47º orden

**Resumen —** Se reporta la experiencia de reconstruir, verificar, refactorizar y documentar un modelo dinámico no lineal de 47º orden de una unidad termoeléctrica de 600 MW con caldera de domo —publicado originalmente como listado FORTRAN en una tesis del MIT de 1977— empleando un agente de Inteligencia Artificial Generativa (Claude, en su modalidad de agente de terminal *Claude Code*) como colaborador de programación. El trabajo produjo: (i) una implementación orientada a objetos en MATLAB de 13 clases que reproduce las siete pruebas de emergencia publicadas; (ii) una cadena de siete correcciones de transcripción y calibración, cada una documentada con síntoma, evidencia, causa raíz y efecto; y (iii) un sitio de documentación y aprendizaje de 45 páginas, con su versión impresa A5 de 236 páginas, generado desde una sola fuente. La conclusión central es que la IA generativa acelera de forma sustantiva el trabajo mecánico de transcripción, refactorización y documentación, pero el valor del resultado depende por completo de los *oráculos de verificación numérica* que define el ingeniero: los tres errores más costosos del proyecto fueron invisibles a la lectura —un signo, un anclaje y una unidad— y sólo aparecieron al confrontar el código contra balances físicos y contra las tablas publicadas.

**Palabras clave —** modelado de procesos, planta termoeléctrica, caldera de domo, simulación dinámica, IA generativa, MATLAB, POO, verificación.

---

## 1. Introducción

El modelado dinámico de plantas termoeléctricas es una herramienta central para el diseño de sistemas de control, el entrenamiento de operadores y el análisis de contingencias. A diferencia de un balance térmico estático, un modelo de proceso dinámico debe representar el almacenamiento de masa y energía en cada recipiente, las no linealidades de las relaciones constitutivas (propiedades del vapor, curvas de bombas y ventiladores, característica par–deslizamiento de motores de inducción) y la interacción con el sistema de control, que en unidades grandes llega a tener tantos estados como la planta física.

El modelo que ocupa a este trabajo es el *Digital Computer Model* de la tesis de maestría de P. B. Usoro (MIT, 1977) [1]: **47º orden** —23 estados físicos y 24 del sistema de control analógico— para una unidad de 600 MW con caldera de domo, tiro balanceado y recirculación controlada, operando en modo *boiler-following* contra un bus infinito. El material de partida es exigente: un escaneo de baja resolución del listado FORTRAN impreso, un *deck* de datos con 306 constantes, tablas de estado estacionario y once figuras (V.1–V.11) que documentan siete pruebas de emergencia.

Reconstruir un modelo así plantea tres problemas de naturaleza distinta: **transcripción fiel** de miles de líneas sobre un escaneo donde el reconocimiento óptico de caracteres (OCR) confunde sistemáticamente `1` con `I`, `+` con `-` y los dígitos de los exponentes; **verificación**, en un contexto donde el material original *no es internamente consistente* (las tablas del propio autor resultan inalcanzables con los coeficientes de su propio listado); y **comunicación**, dejar el modelo en un estado en que un tercero pueda abrirlo y reconocer cada ecuación.

Este artículo reporta cómo se abordaron los tres problemas con un agente de IA generativa integrado al flujo de trabajo del repositorio: qué falló, cómo se detectó y qué prácticas resultaron indispensables. El énfasis no está en el modelo como aportación de modelado —es la reimplementación de un modelo clásico— sino en el **método de trabajo humano–agente** y en su trazabilidad.

---

## 2. La planta termoeléctrica y su modelo

### 2.1 La unidad prototipo

El prototipo es una unidad real de **600 MW**, recientemente puesta en servicio al momento de la tesis, lo que permitió verificar el modelo contra datos de fabricante:

| Subsistema | Características |
|---|---|
| Caldera | Combustóleo, tiro balanceado, domo con recirculación controlada; 4.2×10⁶ lb/h a 2600 psig / 1005 °F |
| Recalentamiento | 625 °F → 1000 °F, con recirculación de gases e inclinación de quemadores |
| Recirculación | Seis bombas; cuatro bastan para carga plena |
| Tiro | Dos ventiladores de tiro forzado (FD) y dos de tiro inducido (ID) |
| Agua de alimentación | Calentamiento regenerativo, seis extracciones, desaireador, dos bombas de condensado, bomba de alimentación accionada por turbina auxiliar |
| Turbina | Tándem-compound de un recalentamiento: AP + PI + dos elementos BP de doble flujo; 3600 rpm (377 rad/s); 2400 psig / 1000 °F en admisión |
| Generador | 685 600 kVA, trifásico, 60 Hz, 22 kV, enfriado por hidrógeno, fp 0.90 |

Todo el modelo trabaja en **unidades inglesas de ingeniería** (lb/s, Btu/lb, psia, lbf·ft, rad/s), como la fuente original.

### 2.2 Estructura del modelo

Los 23 estados físicos son las densidades y entalpías de los elementos de almacenamiento (domo, sobrecalentadores primario y secundario, cámara de vapor, recalentador, tubería de cruce, desaireador, calentadores y economizador), los volúmenes de agua de domo y desaireador, la temperatura del metal de las paredes de agua, las velocidades de seis grupos de máquinas rotatorias y el ángulo de potencia del generador. Los 24 estados de control son los integradores PI de once lazos y los retardos de primer orden de las demandas de actuador.

Los lazos operan sobre una escala normalizada de 1–5 V y reproducen la práctica clásica de control de calderas: **maestro de caldera** (presión de estrangulamiento contra 2415 psia), **aire** y **combustible** con *cross-limits* (el aire toma el máximo y el combustible el mínimo, de modo que el aire siempre adelanta al combustible), **presión de hogar**, **recirculación de gases**, **turbina de la bomba de alimentación**, **nivel de domo** en control de tres elementos, **nivel de desaireador**, **temperatura de recalentamiento** vía inclinación de quemadores, **temperatura de sobrecalentamiento** vía atemperación y **turbina/gobernador** con estatismo.

La integración usa **Runge–Kutta de cuarto orden a paso fijo de 0.1 s**, el mismo esquema (rutina DYSYS) de la tesis. La elección no es incidental: el par oscilatorio del turbogenerador (velocidad y ángulo de potencia) está deliberadamente sin amortiguar y es un oscilador marginalmente estable a ≈1.8 rad/s; RK4 es débilmente estable ahí, mientras Euler explícito diverge para cualquier paso.

### 2.3 Las siete pruebas de emergencia

La verificación se apoya en las pruebas publicadas: cuatro rampas de carga a 15 %/min (100→77.5 %, 77.5→50 %, 50→77.5 %, 77.5→100 %), una caída escalón de 30 % en la tensión de línea, una caída de frecuencia de red de 60 a 56 Hz y la pérdida de un par de ventiladores FD/ID a carga plena. Las tres últimas justifican la aportación principal del modelo original: las auxiliares se modelan **con sus motores de inducción**, dependientes de tensión y frecuencia, y el lado de agua de alimentación y condensado se modela explícitamente —algo habitualmente omitido, pero que puede limitar la respuesta y provocar disparos.

---

## 3. Inteligencia Artificial Generativa en el flujo de trabajo

### 3.1 Modalidad de uso

Se utilizó **Claude** en su modalidad de agente de línea de comandos (*Claude Code*), que opera dentro del directorio del proyecto con capacidad de leer y escribir archivos, ejecutar comandos —incluido `matlab -batch` en modo *headless*—, consultar el historial de Git y mantener notas persistentes. La interacción no fue de tipo pregunta–respuesta sino de tipo **sesión de trabajo**: se encomendaban objetivos de ingeniería ("cierra el balance de par de la bomba de alimentación en las condiciones iniciales", "reproduce la Figura V.10") y el agente proponía hipótesis, editaba el código, lanzaba simulaciones en segundo plano y reportaba números.

Los roles desempeñados, en orden de valor aportado, fueron: **transcriptor y traductor** (FORTRAN → MATLAB, y después scripts planos → clases: trabajo mecánico, voluminoso y propenso al error humano por fatiga, exactamente donde un modelo de lenguaje rinde); **auditor de consistencia** (verificar las 306 constantes contra el escaneo, comparar cada fragmento citado en la documentación contra la fuente real); **refactorizador**, preservando equivalencia bit a bit; **documentalista**, con la disciplina de mantener 46 páginas enlazadas y consistentes con el código; y **operador de experimentos**, lanzando las siete pruebas en paralelo y tabulando resultados.

### 3.2 El protocolo de verificación

La lección operativa central se formalizó como procedimiento de mantenimiento escrito en el propio repositorio:

1. **Verificar contra el escaneo, nunca contra el OCR.** El texto reconocido sirve para *localizar*; la imagen impresa es la única fuente citable.
2. **Usar oráculos baratos.** Tres verificaciones detectaron casi todos los defectos: evaluar la derivada en las condiciones iniciales publicadas (cualquier $|\dot x|$ lejos de cero señala un subsistema concreto); cierres de balance dentro de un subsistema; y comparar puntos de operación estabilizados contra las tablas, donde combustible, aire, flujo de vapor y presión de domo deben caer dentro de ~0.5 %.
3. **Corregir en ambos lados**, modelo nuevo y port heredado, para que la prueba de equivalencia siga siendo significativa.
4. **Ejecutar el arnés de equivalencia** tras cualquier edición del modelo (§4.8).
5. **Recalcular los puntos de operación** si cambió la física; omitirlo deja las pruebas arrancando desde los equilibrios del modelo anterior.
6. **Barrer las siete pruebas**, porque una corrección que mejora una puede mover las otras.
7. **Actualizar el registro**: números actuales en la documentación de ingeniería; la *historia* (síntoma → hallazgo → causa raíz → cambio) en la bitácora del sitio.

### 3.3 Límites observados

**El agente no distingue una lectura plausible de una correcta.** Ante un escaneo ambiguo produce la variante *sintácticamente natural*, que en dos ocasiones fue la equivocada (§4.2 y §4.4); sin oráculo numérico el error habría persistido, porque el código compila y corre. **Toda cifra requiere ejecución real**: las cifras "recordadas" entre sesiones se trataron siempre como hipótesis. Y **la memoria de proyecto debe ser explícita**: el repositorio funciona como memoria externa, y una política escrita —por ejemplo, que las páginas del sitio describen sólo el modelo actual y que la historia vive en una bitácora— evita la deriva entre sesiones.

---

## 4. Problemas y soluciones

Cada entrada sigue el formato *síntoma → hallazgo → causa raíz → cambio*, tal como quedó registrada en la bitácora del proyecto.

### 4.1 Estados de velocidad congelados

El port original (2024) fijaba a cero las derivadas de velocidad de la turbina de la bomba de alimentación y del turbogenerador: con ellas activas, la simulación divergía. La causa no era la física sino la integración —el driver integraba una derivada congelada, equivalente a Euler explícito, que diverge sobre el par oscilatorio no amortiguado para cualquier paso—. El cambio fue una derivada verdadera $f(t,x)$ de 47 estados integrada con RK4 a 0.1 s, el propio esquema de la tesis.

### 4.2 Anclaje del vapor de cruce (CRSTAT)

El balance de par de la turbina de la bomba de alimentación no cerraba en las condiciones iniciales publicadas. La causa fue una ambigüedad del escaneo en la línea de eficiencia isentrópica: la forma correcta ancla la expansión en la entalpía de entrada, y la resolución de la imagen hacía natural la lectura contraria. Corregido el anclaje, el balance cierra a cuatro cifras. Fue la primera demostración del principio que gobernó el resto del proyecto: **la física audita a la matemática**.

### 4.3 Unidades de la inercia del turbogenerador

La prueba 6 (60→56 Hz) era imposible: el generador perdía sincronismo, el gobernador cerraba y la planta colapsaba, contradiciendo la figura publicada. El *deck* lista una inercia de 625 000 que, tomada como slug·ft², implica una constante de inercia $H \approx 88$ s, un orden de magnitud sobre cualquier máquina real (típico 3–9 s). La evidencia decisiva es dinámica: con el valor listado, la desaceleración exigida por la rampa de 0.8 Hz/s es ≈5 rad/s² contra una capacidad de arrastre de ≈2.3 rad/s². Leída como $WR^2$ en lbm·ft² y dividida entre $g_c = 32.174$ da $H \approx 2.7$ s. Las demás inercias de rotor se conservan como están listadas: la prueba 5 las valida a través de las constantes de tiempo de desaceleración de bombas y ventiladores.

### 4.4 El signo del calor específico medio (HXFER) — un carácter

**Síntoma.** Todo punto de operación estabilizado exigía ≈10 % más combustible y aire que las tablas publicadas, **a toda carga**; la prueba 4 se estancaba cerca de 485 MW con la demanda de aire saturada.

**Hallazgo.** Una auditoría energética mostró que la fracción absorbida del calor del combustible era 80 % donde la tesis implicaba ≈88 %. Eso acotó la búsqueda al lado de transferencia de calor, y la lectura carácter por carácter del listado **impreso** reveló la discrepancia.

**Causa raíz.** El calor específico medio del gas sobre un banco convectivo es `SG = Z1 + Z2*(TG1 + TGO)` en el listado —una **suma**, porque el calor específico ajustado es lineal en la temperatura y su media sobre entrada y salida conserva la suma, consistente con la cuadrática de temperatura de salida de la propia subrutina—. El port tenía una resta, subestimando el calor entregado por los cuatro bancos convectivos en toda condición de operación.

**Cambio.** El signo correcto, aplicado en ambos modelos. La fracción absorbida pasó de 80 % a 87.6 %, las condiciones iniciales publicadas se volvieron un cuasi-equilibrio y los puntos recalculados aterrizaron sobre las tablas:

| Variable (77.5 % de carga) | Modelo | Tabla V.2 | Error |
|---|---|---|---|
| Flujo de combustible | 63.62 lb/s | 63.3 lb/s | +0.5 % |
| Flujo de aire | 976.6 lb/s | 972.1 lb/s | +0.5 % |
| Flujo de vapor principal | 811.4 lb/s | 813.4 lb/s | −0.2 % |
| Presión de domo | 2602.1 psia | 2603.5 psia | −0.05 % |

Es el hallazgo más ilustrativo del proyecto: **un carácter** produjo un sesgo sistemático del 10 % que ninguna revisión de estilo, ninguna prueba unitaria y ninguna lectura del OCR habrían detectado.

### 4.5 Anti-windup del integrador y compensaciones por derivada

En saturaciones prolongadas (pruebas 4, 6 y 7) los integradores derivaban muy por encima de sus límites de 5 V. La causa raíz fue una diferencia de semántica de lenguaje, no de modelado: el FORTRAN pasa los estados a sus subrutinas limitadoras **por referencia**, de modo que los estados almacenados quedan saturados en sitio —el anti-windup gratuito del hardware analógico—, mientras que el port limitaba copias. La solución fue saturar explícitamente los estados de control **después de cada paso RK4**. En la misma revisión se implementaron cuatro señales de compensación $d/dt$ de los diagramas de bloques originales, que el port tenía en cero, como diferencias hacia atrás por paso comprometido; sus ganancias de *deck* son ±0.01, de modo que se implementaron por fidelidad, no por desempeño. Ambos casos obligaron a una distinción arquitectónica útil: hay comportamientos que pertenecen al *paso de integración* y no a la derivada pura.

### 4.6 Calibración de las curvas de ventiladores (el techo de aire)

**Síntoma.** La planta no podía **sostener** el 100 %: bajo demanda constante de carga plena entraba en ciclo límite entre 574 y 606 MW con periodo de ~400 s y las paletas de aire saturadas en 5 V; la prueba 6 se estabilizaba ≈4 % por debajo de su figura.

**Hallazgo.** El sondeo estático de la red aire-gas mostró que el *deck* impreso entrega a lo sumo ≈1219 lb/s de aire con ambos juegos de paletas totalmente abiertos, mientras el *cross-limit* de combustión necesita 1230.0 lb/s para sostener el combustible nominal — y el propio estado inicial afirma que su comando de paletas (≈4.55 V) entrega 1230.3 lb/s, cifra que el listado impreso **no puede producir con ningún comando**. El *deck* impreso corría el punto nominal con margen de aire cero.

**Causa raíz.** Una inconsistencia interna de la tesis: sus estados estacionarios publicados son inalcanzables con sus propios coeficientes de ventilador. Las corridas publicadas usaron ventiladores más potentes que el listado.

**Cambio.** Un factor de 1.10 sobre los seis coeficientes de Δ*P* de ventilador: mismas velocidades y misma ley de paletas, 10 % más de carga desarrollada, ≈5 % más de aire entregable. El valor **no se ajustó al punto de 100 %** sino a los datos publicados *fuera de diseño*: ×1.10 coloca el asentamiento de la prueba 6 sobre su figura (535.5 MW / 2115 psia contra ≈537 / 2125), mientras el *deck* sin calibrar da 515 / 2035 y el ×1.23 que reproduciría exactamente la lectura de 4.55 V sobrepasa (562 / 2225); una calibración por el lado de la fricción se rechazó con la misma evidencia.

Esta entrada es cualitativamente distinta de las anteriores: **no es una corrección de transcripción sino una decisión de ingeniería**, y está etiquetada como tal en el repositorio. La distinción importa, porque un agente generativo tiende a presentar ambas cosas con el mismo tono de certeza.

### 4.7 Estado de verificación y residuales

| Prueba | Resultado |
|---|---|
| 1 (100→77.5 %) | Fig. V.1: subimpulso ≈1 %, presión retorna a 2415 psia, velocidad de turbina casi constante |
| 2 (77.5→50 %) | 299.9 MW finales, subimpulso 294 (tesis ≈298 / 295) |
| 3 (50→77.5 %) | Sobreimpulso 471.8 MW (tesis ≈472); caída de presión 2349 vs ≈2354 psia |
| 4 (77.5→100 %) | 600.5 MW a 2415.0 psia, vapor ≈1109 lb/s (tesis 600 / 2415 / ≈1110) |
| 5 (−30 % de tensión) | Velocidades de auxiliares dentro de 0.1–0.5 rad/s de la Fig. V.9, con las mismas constantes de tiempo |
| 6 (60→56 Hz) | Pico 563.7 MW vs ≈563; asentamiento 535.5 MW / 2115 psia vs ≈537 / 2125 |
| 7 (pérdida de un par de ventiladores) | Forma correcta; recuperación 448 MW, ≈25–30 MW **por encima** de la figura |

Los residuales se documentan explícitamente en lugar de ocultarse: (i) la prueba 7 asienta alto y es el único dato levemente **en contra** de la calibración de ventiladores, ya que su único par superviviente también se beneficia de las curvas reforzadas; (ii) existen "dos sabores de 100 %" —evaluado con las ecuaciones verificadas de válvula y turbina, el estado inicial publicado pasa ≈853 lb/s de vapor principal mientras la tabla lista 1109.2 para el mismo punto nominal: son dos cuasi-equilibrios distintos, y el lado tablas/figuras es el que reproducen las pruebas—; (iii) la presión del desaireador queda unos psi por debajo de las tablas.

### 4.8 El arnés de equivalencia

Para impedir regresiones silenciosas durante la refactorización se construyó un arnés que compara la derivada del modelo nuevo contra la del port plano en **127 puntos** $(t,x)$ —condiciones iniciales canónicas, puntos estabilizados, variantes que ejercitan ramas condicionales (gobernador casi cerrado, banda muerta de recirculación de gases), muestras de la trayectoria de la prueba 1 y perturbaciones aleatorias con semilla— más una corrida dual de 500 pasos RK4. Con la inercia restaurada al valor heredado, las 47 componentes y el estado final deben coincidir **exactamente**; con los parámetros de producción, la única diferencia admitida es la componente 16, escalada por exactamente 32.174. Las dos excepciones están documentadas como exclusiones explícitas, no como tolerancias.

---

## 5. Programación orientada a objetos

### 5.1 Del script plano al paquete de clases

El punto de partida era el estilo habitual de la simulación científica heredada: scripts planos con variables globales, constantes definidas en tres scripts que se re-ejecutaban **en cada evaluación de la derivada**, y ~2350 líneas sin fronteras internas. El resultado es un paquete MATLAB (`+model`) de 13 clases:

| Clase | Tipo | Responsabilidad | Líneas |
|---|---|---|---|
| `Parameters` | valor, **generada** | 306 constantes con nombres de la tesis | 323 |
| `StateVector` | estática | índices y desempaquetado de los 47 estados | 76 |
| `InitialConditions` | estática | estado canónico de 100 % y puntos estabilizados | 46 |
| `SteamTables` | estática | 16 ajustes polinomiales agua/vapor | 183 |
| `Hydraulics` | estática | redes de flujo en forma cerrada | 185 |
| `Turbomachinery` | estática | extracciones y pares de máquinas | 67 |
| `HeatTransfer` | estática | hogar radiante y bancos convectivos | 67 |
| `VesselDynamics` | estática | balances de recipientes saturados | 39 |
| `PowerPlant` | *handle* | proceso físico: álgebra y 23 derivadas | 338 |
| `ControlSystem` | *handle* | transductores y once lazos: 24 derivadas | 370 |
| `LoadProfile` | valor | demanda de carga $ldc(t)$, escenarios | 71 |
| `GridProfile` | valor | frecuencia y tensión de red | 61 |
| `Simulator` | *handle* | RK4, registro y ensamblado de $f(t,x)$ | 159 |

### 5.2 Decisiones de diseño

**Tres tipos de clase, tres semánticas.** Las clases *estáticas* agrupan funciones puras sin estado: son bibliotecas de física. Las clases *de valor* representan datos configurables copiables — un estudio paramétrico se escribe copiando el objeto de parámetros y modificando un campo, sin riesgo de *aliasing*. Las clases *handle* tienen identidad y estado mutable entre pasos.

**Los nombres de la tesis se conservan.** Constantes, señales y estados mantienen sus nombres FORTRAN. Es contraintuitivo —parecen crípticos durante un día— pero convierte cada identificador en referencia cruzada directa contra las ecuaciones originales; sin ello, la verificación contra el listado sería impracticable. Sólo la envoltura sigue el estilo moderno de MATLAB. La nomenclatura además resulta sistemática: la primera letra codifica la magnitud (`w` flujo másico, `h` entalpía, `r` densidad, `p` presión, `q` flujo de calor, `n` velocidad de eje) y la cola nombra el componente, de modo que el significado suele poder *derivarse* sin consultarlo.

**`Parameters` se genera, no se teclea.** Transcribir 306 constantes a mano es una lotería de erratas; el archivo se genera mecánicamente desde los scripts heredados y sus cifras se verificaron contra el escaneo del *deck*. Los coeficientes de ajuste locales de subrutina permanecen locales, como en el FORTRAN: son internos de una correlación, no parámetros de planta ajustables.

**`PowerPlant` es una clase, no ocho objetos de componente.** Decisión deliberada contra el impulso de "un objeto por componente": el álgebra del proceso es un sistema fuertemente acoplado que se resuelve en orden fijo, y dividirlo habría añadido indirección sin desacoplar nada real. La estructura por subsistemas se expresa como métodos privados sobre un **bus de señales** compartido, donde cada evaluación acumula todos los intermedios bajo sus nombres de la tesis; los lazos leen de ahí sus variables medidas y el registrador toma de ahí sus columnas. Es el equivalente en software de la instrumentación de la planta. La lección general: en modelos de proceso, la frontera natural de objeto es la que corresponde a una **frontera de interfaz real** (planta ↔ control ↔ escenario ↔ integrador), no la del diagrama de tuberías.

### 5.3 Resultados

- **Desempeño:** una corrida de 700 s de la prueba 1 pasó de **217.3 s a 18.4 s** (≈12×), principalmente porque las constantes dejaron de recalcularse en cada una de las 28 000 evaluaciones de la derivada.
- **Extensibilidad:** un escenario nuevo es un manejador de función; una perturbación de red es un objeto de perfil; un experimento de control es una subclase que sobreescribe las derivadas sin tocar la planta; otro integrador es una llamada directa sobre la derivada pública, que se mantuvo libre de efectos colaterales.
- **Auditabilidad:** la equivalencia con el port heredado es demostrable a demanda en ~1 min de cómputo.

La refactorización fue precisamente la tarea donde el agente aportó más volumen con menos riesgo: es una transformación estructural con criterio de aceptación objetivo y automatizable. Ése es el patrón general — **la IA generativa rinde mejor donde verificar es más barato que hacer**.

---

## 6. Documentación: el trabajo en `ui/`

### 6.1 Criterio de éxito y estructura

Un modelo de 47 estados y 306 constantes que sólo su autor entiende tiene vida útil corta. El objetivo se fijó de forma comprobable: **quien termine de leer el sitio en orden debe poder abrir cualquier archivo del modelo y reconocer cada ecuación**. El público supuesto tiene álgebra avanzada y una primera exposición a ecuaciones diferenciales; todo lo demás —termodinámica, transferencia de calor, turbomaquinaria, control, integración numérica— se enseña a la profundidad que el modelo realmente necesita.

El sitio consta de **45 páginas autoradas** (≈36 000 palabras) en tres secciones ordenadas por dependencia: **Conocimientos básicos** (14 páginas: unidades, estados y EDO, balances, propiedades del agua, tablas de vapor, flujo, bombas y ventiladores, turbinas, transferencia de calor, maquinaria rotatoria, generador y red, control realimentado, prácticas de control e integración numérica); **La planta** (17 páginas: componente por componente del hogar al generador, los lazos por lado, las siete pruebas y la bitácora); y **El código** (14 páginas: archivo por archivo del paquete `+model`, cerrando con tres recorridos de *ecuación a código*). Cada página de planta sigue una receta fija: por qué existe → cómo funciona → métricas al 100 % → ecuaciones gobernantes → dinámica (qué estados viven ahí) → qué prueba lo estresa.

### 6.2 Arquitectura técnica

| Componente | Elección | Nota |
|---|---|---|
| Empaquetador | webpack 5 | construcción multipágina, recarga en vivo |
| Lenguaje | TypeScript estricto | componentes y ayudantes de construcción |
| Estilos | Bootstrap 5 vía Sass | sin jQuery |
| Matemáticas | KaTeX **en tiempo de construcción** | el navegador sólo recibe CSS |
| Resaltado | Prism.js (`matlab`, `fortran`) | pre-resaltado en Node |
| Contenido | Markdown + *front-matter* | un archivo por página |

La decisión de arquitectura es **multipágina, no aplicación de página única**: cada página compila a su propio `.html`, lo que da enlaces profundos, hospedaje estático trivial y ningún enrutador. La cáscara compartida (navegación, barra lateral, paginador, tabla de contenidos) se inyecta en tiempo de construcción; el paquete de tiempo de ejecución sólo maneja colapso de barra lateral, tema y resaltado de sección activa.

### 6.3 Los mecanismos que impiden que la documentación mienta

Éste es el aporte metodológico de la sección: la documentación técnica se degrada porque nada la obliga a seguir al código. Se instalaron cinco mecanismos que convierten esa degradación en un **error de construcción**:

1. **Manifiesto único.** Un archivo declara secciones, orden y títulos; barra lateral, paginador y verificador de enlaces se derivan de él. Una página fuera del manifiesto no existe; una entrada sin archivo rompe la construcción.
2. **Los enlaces rotos rompen la construcción.** Los enlaces internos se resuelven contra el manifiesto y un identificador desconocido lanza excepción, en lugar de producir un enlace muerto.
3. **Los listados de código se leen de la fuente.** Las páginas que declaran un archivo fuente obtienen un modal de "ver código" **leído desde `src/` en tiempo de construcción**: los listados no pueden envejecer y renombrar un archivo del modelo rompe la construcción. Es la única excepción sancionada al aislamiento del sitio, y existe para eliminar una clase entera de mentira.
4. **Glosario con verificación automática.** Cada abreviatura se expande en su primer uso y toda ocurrencia se envuelve con su título largo desde un glosario central; una verificación señala cualquier token en mayúsculas ausente de él. Cerca de cien identificadores de la tesis obtienen además información emergente al pasar el cursor.
5. **Política de contenido.** Las páginas describen **sólo el modelo actual**; toda la historia de correcciones vive en una única página de bitácora —fuente de la §4 de este artículo—. Sin esta regla, cada corrección deja un sedimento de "antes el modelo hacía X" que vuelve las páginas ilegibles en meses.

Se añade una lista de verificación posterior a cada cambio: construir sin salida del verificador de abreviaturas, barrer el HTML generado en busca de matemáticas sin renderizar y —si se tocó la infraestructura compartida— comprobar que el sitio quede **idéntico byte a byte** contra una construcción con el cambio revertido.

### 6.4 El libro impreso y el tablero interactivo

El mismo contenido compila a un **libro A5 de 236 páginas** en PDF mediante Paged.js. El renderizador **no se bifurcó**: sitio y libro llaman a la misma función de renderizado, y los ganchos opcionales (resolución de enlaces cruzados, prefijo de identificadores, modales y numeración de ecuaciones) son lo único que el libro sobreescribe, con valores por omisión que reproducen el comportamiento del sitio. Así, una edición de contenido fluye a los dos productos; la regla de redacción correspondiente es mantener el texto neutral respecto al medio ("haz clic en el componente" es falso en papel).

Complementa al sitio un tablero interactivo en MATLAB (568 líneas, construido programáticamente y sin archivos binarios de interfaz): un esquemático cuyos bloques son pulsables y abren gráficas en vivo del componente, con selector de escenario (las siete pruebas o retención estacionaria), controles de reproducción, panel de entradas (demanda de carga, frecuencia y tensión de red, ventiladores en servicio) y selector de velocidad. Avanza con el mismo método de paso del simulador que las pruebas por lotes, de modo que no existe una segunda implementación que pueda divergir.

---

## 7. Conclusiones

**1. La IA generativa desplaza el cuello de botella, no lo elimina.** Transcribir, refactorizar y documentar dejaron de ser las tareas caras; la tarea cara pasó a ser **decidir qué verificar y contra qué**. Los tres defectos más costosos —un signo, un anclaje y una unidad— producían código sintácticamente impecable, ejecutable y silenciosamente equivocado; ninguno era detectable leyendo, y los tres cayeron ante un oráculo numérico barato.

**2. Los oráculos deben ser físicos, no de software.** En modelado de procesos la prueba unitaria clásica tiene poco que morder: no existe un valor esperado conocido para la derivada de una entalpía. Los oráculos que funcionaron son de ingeniería: el residual de la derivada en un equilibrio publicado, el cierre de un balance de par, la comparación de un punto estabilizado contra datos de fabricante y la consistencia dinámica —una maniobra que la máquina real sobrevive y el modelo no denuncia un parámetro—. Conviene formularlos **antes** de transcribir.

**3. Verificar contra la fuente primaria, no contra su digitalización.** El OCR es herramienta de búsqueda, no fuente: dos de las siete correcciones eran literalmente invisibles en el texto reconocido.

**4. La honestidad documentada es parte del resultado.** El modelo no reproduce todo: la prueba 7 asienta 25–30 MW alto, hay una inconsistencia interna de la fuente sobre qué significa "100 %", y la calibración de ventiladores es una decisión de ingeniería, no una transcripción. Registrarlo con su evidencia —incluido el dato que va en contra— es lo que vuelve el modelo utilizable por un tercero. Un agente generativo tiende a la afirmación conclusiva; obligarlo a mantener una sección de residuales conocidos es una intervención metodológica del ingeniero.

**5. La orientación a objetos vale por la frontera, no por la taxonomía.** El beneficio no vino de "un objeto por componente" —rechazado explícitamente— sino de separar planta, control, escenario e integrador, que son las fronteras por las que efectivamente se experimenta. Los subproductos medibles fueron un factor de 12 en velocidad y una prueba de equivalencia automatizable.

**6. La documentación debe estar acoplada mecánicamente al código.** Enlaces verificados en construcción, listados leídos de la fuente, glosarios con verificación automática y una política escrita sobre dónde vive la historia: sin estos mecanismos, la documentación generada por un agente es abundante y efímera; con ellos, 46 páginas y ~36 000 palabras se mantuvieron alineadas con el código a lo largo de decenas de sesiones.

### Trabajo futuro

- **Modo de control coordinado:** el punto de ajuste programado de presión ya existe en el código y luego se sobreescribe con la constante de 2415 psia; una bandera de modo habilitaría operación a presión deslizante, que la tesis menciona pero nunca grafica.
- **Modelo estándar de 27º orden:** el modelo reducido del apéndice permitiría reproducir las figuras de comparación y daría un modelo rápido para diseño de control.
- **Aplicación a unidades nacionales:** los parámetros son físicos (geometría, propiedades de materiales, datos de fabricante) y no coeficientes identificados, lo que facilita re-parametrizar hacia unidades termoeléctricas mexicanas — la extensión de mayor valor para el trabajo del centro.
- **Port a la web:** una traducción del núcleo a TypeScript/WebAssembly integraría la simulación al propio sitio, cerrando el ciclo entre leer y experimentar.

---

## Referencias

[1] P. B. Usoro, *Modeling and Simulation of a Drum Boiler-Turbine Power Plant Under Emergency State Control*, tesis de maestría, Departamento de Ingeniería Mecánica, Massachusetts Institute of Technology, mayo de 1977, 305 pp. Asesor: Prof. D. N. Wormley. MIT DSpace, `hdl:1721.1/16301`.

[2] Repositorio del proyecto: implementación orientada a objetos en MATLAB, arnés de equivalencia, sitio de documentación y libro. Documentos internos: `docs/model.md` (arquitectura, validación por prueba, offsets conocidos, flujo de mantenimiento), `docs/thesis_notes.md` (resumen de la tesis y referencias al listado), `docs/ui.md` (arquitectura del sitio y del libro), `ui/content/plant/changelog.md` (bitácora de correcciones) y `deprecated/README.md` (port heredado y prueba de equivalencia).

[3] Anthropic, *Claude* y *Claude Code* — modelo de lenguaje y agente de programación en terminal. Modalidad de uso reportada en este trabajo.

---

*Documento de trabajo — primera versión. CENIDET, agosto de 2026.*
