import Foundation

// Los días se guardan como "2026-12-28" y no como instante, para que un viaje o
// un cambio de hora no mueva una vacuna de día.

private var calendario: Calendar {
  var c = Calendar(identifier: .gregorian)
  c.timeZone = .current
  return c
}

extension Date {
  /// Al más cercano: hacia abajo, leer y volver a escribir la misma hora podía restarle uno.
  var ms: Int { Int((timeIntervalSince1970 * 1000).rounded()) }
  init(ms: Int) { self.init(timeIntervalSince1970: Double(ms) / 1000) }

  var iso: String {
    let c = calendario.dateComponents([.year, .month, .day], from: self)
    return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
  }

  init?(iso: String?) {
    guard let iso, iso.wholeMatch(of: /\d{4}-\d{2}-\d{2}/) != nil else { return nil }
    let p = iso.split(separator: "-").compactMap { Int($0) }
    guard let d = calendario.date(from: DateComponents(year: p[0], month: p[1], day: p[2])) else {
      return nil
    }
    self = d
  }

  var soloDia: Date { calendario.startOfDay(for: self) }

  /// 1 = lunes … 7 = domingo.
  var diaDeSemana: Int { (calendario.component(.weekday, from: self) + 5) % 7 + 1 }

  /// Días de calendario, no de 24 horas: el del cambio de hora dura 23 o 25.
  func mas(dias: Int) -> Date { calendario.date(byAdding: .day, value: dias, to: soloDia)!.soloDia }

  func mas(meses: Int) -> Date { calendario.date(byAdding: .month, value: meses, to: soloDia)!.soloDia }

  func dias(hasta otro: Date) -> Int {
    var utc = Calendar(identifier: .gregorian)
    utc.timeZone = .gmt
    func medianoche(_ d: Date) -> Date {
      utc.date(from: calendario.dateComponents([.year, .month, .day], from: d))!
    }
    return utc.dateComponents([.day], from: medianoche(self), to: medianoche(otro)).day!
  }

  /// `hora` es "08:30".
  func con(hora: String) -> Date {
    let p = hora.split(separator: ":").map { Int($0) }
    var c = calendario.dateComponents([.year, .month, .day], from: self)
    c.hour = p.first.flatMap { $0 } ?? 9
    c.minute = p.count > 1 ? p[1] ?? 0 : 0
    return calendario.date(from: c)!
  }

  var hora: String {
    let c = calendario.dateComponents([.hour, .minute], from: self)
    return String(format: "%02d:%02d", c.hour!, c.minute!)
  }

  var componentes: DateComponents {
    calendario.dateComponents([.year, .month, .day, .hour, .minute], from: self)
  }

  func minutos(_ n: Int) -> Date { addingTimeInterval(Double(n) * 60) }
}
