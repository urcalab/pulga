import Foundation

/// Con 24 horas siempre, igual que el resto de la app.
let espanol = Locale(identifier: "es_CL@hours=h23")

func escribir(_ fecha: Date, _ formato: String) -> String {
  let f = DateFormatter()
  f.locale = Locale(identifier: "es")
  f.dateFormat = formato
  return f.string(from: fecha)
}

func contar(_ n: Int, _ uno: String, _ varios: String) -> String { "\(n) \(n == 1 ? uno : varios)" }

func fechaCorta(_ iso: String?) -> String {
  Date(iso: iso).map { escribir($0, "d MMM y") } ?? ""
}

func cuantoFalta(_ iso: String, _ ahora: Date) -> String {
  guard let dia = Date(iso: iso) else { return "" }
  switch ahora.dias(hasta: dia) {
  case 0: return "Es hoy"
  case 1: return "Mañana"
  case -1: return "Venció ayer"
  case let n where n < 0: return "Venció hace \(-n) días"
  case let n where n < 60: return "En \(n) días"
  case let n: return "En \(Int((Double(n) / 30.4).rounded())) meses"
  }
}

func edad(_ nacimiento: String?, _ ahora: Date) -> String? {
  guard let nacio = Date(iso: nacimiento), nacio <= ahora else { return nil }
  let n = nacio.componentes
  let a = ahora.componentes
  var meses = (a.year! - n.year!) * 12 + a.month! - n.month!
  if a.day! < n.day! { meses -= 1 }
  if meses < 2 { return contar(nacio.dias(hasta: ahora) / 7, "semana", "semanas") }
  if meses < 12 { return contar(meses, "mes", "meses") }
  let anos = contar(meses / 12, "año", "años")
  let resto = meses % 12
  return resto == 0 ? anos : "\(anos) y \(contar(resto, "mes", "meses"))"
}

func duracionTexto(_ segundos: TimeInterval) -> String {
  let minutos = Int(segundos) / 60
  return minutos >= 60 ? "\(minutos / 60) h \(minutos % 60) min" : "\(minutos) min"
}

/// Con un espacio que no se corta, para que «kg» no quede solo en otra línea.
func kilos(_ kg: Double) -> String {
  "\(kg.formatted(.number.precision(.fractionLength(0...1)).grouping(.never).locale(espanol)))\u{a0}kg"
}

/// "12,5" y "12.5" valen lo mismo.
func leerKilos(_ texto: String) -> Double? {
  guard let v = Double(texto.recortado.replacingOccurrences(of: ",", with: ".")), v > 0, v < 200
  else { return nil }
  return v
}

extension Hogar {
  func detalle(_ h: Hecho, conNota: Bool = true) -> String {
    [
      h.inicio.hora, persona(h.persona)?.nombre ?? "Alguien", h.duracion.map(duracionTexto),
      h.pipi ? "pipí" : nil, h.popo ? "popó" : nil, conNota ? h.nota : nil,
    ].compactMap { $0 }.joined(separator: " · ")
  }

  func cuantasFotos(_ h: Hecho) -> String? {
    let suyas = fotos(de: h.id)
    let videos = suyas.filter(\.esVideo).count
    let partes = [(suyas.count - videos, "foto"), (videos, "video")]
      .filter { $0.0 > 0 }.map { "\($0.0) \($0.1)\($0.0 == 1 ? "" : "s")" }
    return partes.isEmpty ? nil : partes.joined(separator: " y ")
  }
}
