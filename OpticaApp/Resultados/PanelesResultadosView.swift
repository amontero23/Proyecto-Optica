import SwiftUI
import MedicionCore

/// Los cinco paneles de resultados: lejos, centros de rotación, cerca, montura y parámetros.
/// En horizontal van en una fila; en vertical, en dos columnas.
struct PanelesResultadosView: View {
    @Bindable var sesion: SesionMedicion
    let resultado: ResultadoMedicion

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 12) { paneles }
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
            Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                GridRow { Text(""); Encabezado("DNP"); Encabezado("Inset"); Encabezado("Altura") }
                ForEach(Ojo.allCases, id: \.self) { ojo in
                    GridRow {
                        Text(ojo.abreviatura)
                        Celda(r.dnpCerca?[ojo]); Celda(r.inset?[ojo]); Celda(r.alturaCerca?[ojo])
                    }
                }
                GridRow {
                    Text("Dist. lectura (cm)").gridCellColumns(2)
                    if r.cercaMedida {
                        Celda(r.distanciaLecturaCM)
                    } else {
                        CampoNumero(valor: $sesion.registro.parametros.distanciaLecturaCM)
                    }
                    Text("")
                }
                if !r.cercaMedida {
                    GridRow {
                        Text("Corredor").gridCellColumns(2)
                        CampoNumero(valor: $sesion.registro.parametros.corredorMM)
                        Text("")
                    }
                }
            }
        }

        Panel("Montura") {
            Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 8) {
                GridRow { Text("A"); Celda(r.montura.a) }
                GridRow { Text("B"); Celda(r.montura.b) }
                GridRow { Text("P"); Celda(r.montura.puente) }
                GridRow { Text("ED"); Celda(r.montura.ed) }
                GridRow {
                    Text("Tipo")
                    Picker("Tipo", selection: $sesion.registro.parametros.tipoMontura) {
                        ForEach(TipoMontura.allCases, id: \.self) { Text($0.nombre).tag($0) }
                    }
                    .labelsHidden()
                }
                GridRow { Text("Bisel"); CampoNumero(valor: $sesion.registro.parametros.biselMM) }
                GridRow {
                    Text("A patilla")
                    CampoOpcional(valor: $sesion.registro.parametros.anchoAroConocidoMM, medido: nil, unidad: "mm")
                }
            }
            Text("Con el A de la patilla, la escala sale de los recuadros de los aros en vez del sensor.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }

        Panel("Parámetros") {
            Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 8) {
                GridRow {
                    Text("Ángulo pantoscópico")
                    CampoOpcional(valor: $sesion.registro.parametros.anguloPantoscopicoManualGrados,
                                  medido: sesion.registro.lejos.flatMap {
                                      CalculadoraMedicion.anguloPantoscopicoMedido(sensor: $0.datosSensor)
                                  },
                                  unidad: "°")
                }
                GridRow {
                    Text("Distancia de vértice")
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
            Text("Deja un campo vacío para usar el valor medido.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

// MARK: Componentes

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
        VStack(spacing: 10) {
            VStack(spacing: 2) {
                Text(titulo).font(.headline)
                if let subtitulo {
                    Text(subtitulo).font(.caption).foregroundStyle(.secondary)
                }
            }
            contenido
        }
        .padding(12)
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
            .frame(minWidth: 56)
            .padding(.vertical, 6)
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 6))
    }
}

private struct CampoNumero: View {
    @Binding var valor: Double

    var body: some View {
        TextField("", value: $valor, format: .number.precision(.fractionLength(0...1)))
            .keyboardType(.decimalPad)
            .multilineTextAlignment(.center)
            .frame(width: 64)
            .padding(.vertical, 6)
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
        .frame(width: 72)
        .padding(.vertical, 6)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 6))
    }
}
