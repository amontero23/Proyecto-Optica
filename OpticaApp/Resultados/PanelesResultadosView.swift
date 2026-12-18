import SwiftUI
import MedicionCore

/// Los cinco paneles de resultados: lejos, centros de rotación, cerca, montura y parámetros.
/// En horizontal van en una fila; en vertical, en dos columnas.
struct PanelesResultadosView: View {
    @Bindable var sesion: SesionMedicion
    let resultado: ResultadoMedicion

    var body: some View {
        ViewThatFits(in: .horizontal) {
            FilaPaneles(espacio: 10) { paneles }
            LazyVGrid(columns: [GridItem(.flexible(), alignment: .top), GridItem(.flexible(), alignment: .top)],
                      spacing: 12) { paneles }
        }
    }

    @ViewBuilder
    private var paneles: some View {
        let r = resultado
        let sensorPrincipal = (sesion.registro.lejos ?? sesion.registro.cerca)?.datosSensor
        // Con la cámara trasera, el centro de rotación sale de la foto de cerca (frontal).
        let sensorERC = CalculadoraMedicion.sensorCentroRotacion(lejos: sesion.registro.lejos?.entrada,
                                                                  cerca: sesion.registro.cerca?.entrada)

        Panel("Visión de lejos") {
            Grid(alignment: .center, horizontalSpacing: 8, verticalSpacing: 8) {
                GridRow { Text(""); Encabezado("DNP"); Encabezado("Altura") }
                ForEach(Ojo.allCases, id: \.self) { ojo in
                    GridRow { Text(ojo.abreviatura); Celda(r.dnpLejos?[ojo]); Celda(r.alturaLejos?[ojo]) }
                }
                GridRow {
                    Text("Distancia total").gridCellColumns(2)
                    Celda(r.distanciaTotal)
                }
            }
        }

        Panel("Centros de rotación") {
            Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                ForEach(Ojo.allCases, id: \.self) { ojo in
                    GridRow { Text(ojo.abreviatura); Celda(r.centroRotacion[ojo]) }
                }
            }
        }

        Panel("Visión de cerca", subtitulo: r.dnpCerca == nil ? nil : (r.cercaMedida ? "Medida" : "Estimada")) {
            Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                GridRow { Text(""); Encabezado("DNP"); Encabezado("Inset"); Encabezado("Altura") }
                ForEach(Ojo.allCases, id: \.self) { ojo in
                    GridRow {
                        Text(ojo.abreviatura)
                        Celda(r.dnpCerca?[ojo]); Celda(r.inset?[ojo]); Celda(r.alturaCerca?[ojo])
                    }
                }
                // Lectura (medida o, si se estimó, editable) y corredor en la misma fila.
                GridRow {
                    Encabezado("Lect. cm")
                    if r.cercaMedida {
                        Celda(r.distanciaLecturaCM)
                    } else {
                        CampoNumero(valor: $sesion.registro.parametros.distanciaLecturaCM)
                    }
                    if r.cercaMedida {
                        Text("")
                        Text("")
                    } else {
                        Encabezado("Corredor")
                        CampoNumero(valor: $sesion.registro.parametros.corredorMM)
                    }
                }
            }
        }

        Panel("Montura") {
            Grid(alignment: .leading, horizontalSpacing: 6, verticalSpacing: 6) {
                GridRow {
                    Text("A"); Celda(r.montura.a)
                    Encabezado("Tipo")
                    // Menú con etiqueta propia: el Picker de menú informaba de un tamaño menor del que ocupaba y,
                    // en horizontal, se partía en dos líneas y desbordaba el panel por abajo.
                    Menu {
                        Picker("Tipo", selection: $sesion.registro.parametros.tipoMontura) {
                            ForEach(TipoMontura.allCases, id: \.self) { Text($0.nombre).tag($0) }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(sesion.registro.parametros.tipoMontura.nombre)
                            Image(systemName: "chevron.up.chevron.down").font(.caption2)
                        }
                        .lineLimit(1)
                        .fixedSize()
                    }
                }
                GridRow {
                    Text("B"); Celda(r.montura.b)
                    Encabezado("Bisel"); CampoNumero(valor: $sesion.registro.parametros.biselMM)
                }
                GridRow {
                    Text("P"); Celda(r.montura.puente)
                    Encabezado("A patilla")
                    CampoOpcional(valor: $sesion.registro.parametros.anchoAroConocidoMM, medido: nil, unidad: "mm")
                }
                GridRow { Text("ED"); Celda(r.montura.ed) }
            }
        }

        Panel("Parámetros") {
            Grid(alignment: .leading, horizontalSpacing: 6, verticalSpacing: 6) {
                GridRow {
                    Text("Pantoscópico")
                    CampoOpcional(valor: $sesion.registro.parametros.anguloPantoscopicoManualGrados,
                                  medido: sesion.registro.lejos.flatMap {
                                      CalculadoraMedicion.anguloPantoscopicoMedido(sensor: $0.datosSensor)
                                  },
                                  unidad: "°")
                }
                GridRow {
                    Text("Vértice")
                    CampoOpcional(valor: $sesion.registro.parametros.distanciaVerticeManualMM,
                                  medido: sensorERC.map {
                                      CalculadoraMedicion.distanciaVertice(sensor: $0, parametros: ParametrosMedicion())
                                  },
                                  unidad: "mm")
                }
                GridRow {
                    Text("Curva")
                    CampoOpcional(valor: $sesion.registro.parametros.curvaManualGrados,
                                  medido: sensorPrincipal.flatMap { CalculadoraMedicion.curvaMedida(sensor: $0) },
                                  unidad: "°")
                }
            }
        }
    }
}

// MARK: Componentes

/// Fila de paneles: cada uno recibe su ancho ideal más una parte igual del espacio sobrante. Un `HStack` los
/// repartía casi a partes iguales y recortaba el más ancho (Montura) en horizontal. Como su ancho ideal es la suma
/// de los ideales, `ViewThatFits` pasa a las dos columnas cuando no caben.
private struct FilaPaneles: Layout {
    var espacio: CGFloat

    private func anchos(_ subviews: Subviews, total: CGFloat?) -> [CGFloat] {
        let ideales = subviews.map { $0.sizeThatFits(.unspecified).width }
        let suma = ideales.reduce(0, +)
        guard let total, total.isFinite, suma > 0 else { return ideales }
        let disponible = max(total - espacio * CGFloat(max(subviews.count - 1, 0)), 0)
        if disponible >= suma {
            let extra = (disponible - suma) / CGFloat(subviews.count)
            return ideales.map { $0 + extra }
        }
        return ideales.map { $0 * disponible / suma }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = anchos(subviews, total: proposal.width)
        let alto = zip(subviews, w)
            .map { $0.sizeThatFits(ProposedViewSize(width: $1, height: proposal.height)).height }
            .max() ?? 0
        return CGSize(width: w.reduce(0, +) + espacio * CGFloat(max(subviews.count - 1, 0)), height: alto)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        for (subview, ancho) in zip(subviews, anchos(subviews, total: bounds.width)) {
            subview.place(at: CGPoint(x: x, y: bounds.minY), anchor: .topLeading,
                          proposal: ProposedViewSize(width: ancho, height: bounds.height))
            x += ancho + espacio
        }
    }
}

private struct Panel<Contenido: View>: View {
    let titulo: String
    let subtitulo: String?
    let contenido: Contenido

    init(_ titulo: String, subtitulo: String? = nil, @ViewBuilder contenido: () -> Contenido) {
        self.titulo = titulo
        self.subtitulo = subtitulo
        self.contenido = contenido()
    }

    var body: some View {
        VStack(spacing: 6) {
            VStack(spacing: 2) {
                Text(titulo).font(.headline)
                if let subtitulo {
                    Text(subtitulo).font(.caption).foregroundStyle(.secondary)
                }
            }
            // Nunca por debajo de su ancho natural: así no se parten textos y el panel mide lo que ocupa.
            contenido.fixedSize(horizontal: true, vertical: false)
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(.background, in: RoundedRectangle(cornerRadius: 16))
    }
}

private struct Encabezado: View {
    let texto: String
    init(_ texto: String) { self.texto = texto }
    var body: some View { Text(texto).font(.caption).foregroundStyle(.secondary) }
}

private struct Celda: View {
    let valor: Double?
    init(_ valor: Double?) { self.valor = valor }

    var body: some View {
        Text(valor.map { String(format: "%.1f", $0) } ?? "—")
            .monospacedDigit()
            .frame(minWidth: 50)
            .padding(.vertical, 4)
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 6))
    }
}

private struct CampoNumero: View {
    @Binding var valor: Double

    var body: some View {
        TextField("", value: $valor, format: .number.precision(.fractionLength(0...1)))
            .keyboardType(.decimalPad)
            .multilineTextAlignment(.center)
            .frame(width: 54)
            .padding(.vertical, 4)
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 6))
    }
}

/// Campo que muestra el valor medido como sugerencia y permite escribir uno manual.
private struct CampoOpcional: View {
    @Binding var valor: Double?
    let medido: Double?
    let unidad: String

    var body: some View {
        TextField(value: $valor, format: .number.precision(.fractionLength(0...1)),
                  prompt: Text(medido.map { String(format: "%.1f", $0) } ?? "—")) {
            Text(unidad)
        }
        .keyboardType(.decimalPad)
        .multilineTextAlignment(.center)
        .frame(width: 64)
        .padding(.vertical, 4)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 6))
    }
}
