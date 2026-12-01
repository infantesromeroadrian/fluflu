import Foundation
import Testing
@testable import FluFlu

struct OllamaFidelityTests {
    @Test(arguments: [
        ("es-ES", "1,125", "1.125"), ("it-IT", "1,125", "1.125"),
        ("de-DE", "1,125", "1.125"), ("pt-BR", "1,125", "1.125"),
        ("en-US", "1.125", "1,125"), ("en-GB", "1.125", "1,125"),
        ("fr-FR", "1,125", "1\u{202f}125")
    ])
    func distinguishesThreeDecimalPlacesFromThousands(identifier: String, decimal: String, grouped: String) {
        let locale = Locale(identifier: identifier)
        func preserves(_ raw: String, _ cleaned: String) -> Bool {
            CleanupGuard.preservesProtectedContent(cleaned: "Mide \(cleaned) metros.", raw: "mide \(raw) metros",
                                                    vocabulary: [], locale: locale)
        }
        #expect(preserves(decimal, decimal))
        #expect(!preserves(decimal, "1125"))
        #expect(!preserves("1125", decimal))
        #expect(!preserves("-" + decimal + "%", "-1125%"))
        #expect(!preserves(decimal, grouped))
        #expect(preserves(grouped, "1125"))
        #expect(preserves("1125", grouped))
        #expect(preserves("+" + grouped + "‰", "+1125‰"))
        #expect(!preserves("+" + grouped + "‰", "1125‰"))
    }

    @Test(arguments: [("es-ES", ",", "Dosis"), ("en-US", ".", "Dose")])
    func preservesDecimalsWithoutAnIntegerPart(identifier: String, separator: String, label: String) {
        let locale = Locale(identifier: identifier)
        func preserves(_ raw: String, _ cleaned: String) -> Bool {
            CleanupGuard.preservesProtectedContent(cleaned: "\(label) \(cleaned)", raw: "\(label) \(raw)",
                                                    vocabulary: [], locale: locale)
        }
        let fraction = separator + "5"
        #expect(!preserves(fraction + " mg", "5 mg"))
        #expect(!preserves("5 mg", fraction + " mg"))
        #expect(preserves(fraction + " mg", "0" + fraction + " mg"))
        #expect(!preserves("−" + fraction + "mg", "0" + fraction + "mg"))
        #expect(preserves("−" + fraction + "%", "-0" + fraction + "%"))
        #expect(!preserves("+" + fraction + "‰", "+0" + fraction + "%"))
        let ambiguous = separator == "," ? ".5" : ",5"
        #expect(preserves(ambiguous, ambiguous))
        #expect(!preserves(ambiguous, "5"))
        #expect(!preserves(ambiguous, "0" + fraction))
    }

    @Test func unresolvedGroupingKeepsItsSpelling() {
        for literal in ["1,125", "1.125", "1,234.567"] {
            #expect(!CleanupGuard.preservesProtectedContent(cleaned: "1125", raw: literal, vocabulary: []))
            #expect(CleanupGuard.preservesProtectedContent(cleaned: literal, raw: literal, vocabulary: []))
        }
    }

    @Test func keepsUnarySignWhenDashTouchesSecondNumber() {
        #expect(!CleanupGuard.preservesProtectedContent(cleaned: "Valores 16 20.", raw: "valores 16 -20", vocabulary: []))
    }

    @Test func permitsWhitespaceSeparatedRange() {
        #expect(CleanupGuard.preservesProtectedContent(cleaned: "Intervalo 16-20.", raw: "intervalo 16 - 20", vocabulary: []))
    }

    @Test(arguments: [" ", "  ", "\t", "\n"])
    func distinguishesRangeSeparatorFromUnarySign(separator: String) {
        for (lower, upper) in [("16", "20"), ("2.5", "3.5"), ("1e3", "2e3")] {
            let raw = "intervalo \(lower)\(separator)-\(separator)\(upper)"
            let compact = "Intervalo \(lower)-\(upper)."
            #expect(CleanupGuard.preservesProtectedContent(cleaned: compact, raw: raw, vocabulary: []))
            #expect(CleanupGuard.preservesProtectedContent(cleaned: raw, raw: compact, vocabulary: []))
        }
        #expect(CleanupGuard.preservesProtectedContent(cleaned: "Intervalo -16-20.", raw: "intervalo -\(separator)16 -\(separator)20", vocabulary: []))
        #expect(CleanupGuard.preservesProtectedContent(cleaned: "Intervalo 16--20.", raw: "intervalo 16 - -\(separator)20", vocabulary: []))
        #expect(CleanupGuard.preservesProtectedContent(cleaned: "Intervalo 16-+20.", raw: "intervalo 16 - +\(separator)20", vocabulary: []))
        #expect(!CleanupGuard.preservesProtectedContent(cleaned: "Intervalo 16-20.", raw: "intervalo -\(separator)16 - 20", vocabulary: []))
        #expect(!CleanupGuard.preservesProtectedContent(cleaned: "Intervalo 16-20.", raw: "intervalo 16 - -\(separator)20", vocabulary: []))
        #expect(!CleanupGuard.preservesProtectedContent(cleaned: "Valores 16, 20.", raw: "valores 16, -\(separator)20", vocabulary: []))
        #expect(!CleanupGuard.preservesProtectedContent(cleaned: "Valores 16 y 20.", raw: "valores 16 y -\(separator)20", vocabulary: []))
        #expect(!CleanupGuard.preservesProtectedContent(cleaned: "Valores 16, 20.", raw: "valores 16, -\(separator)veinte", vocabulary: []))
        #expect(!CleanupGuard.preservesProtectedContent(cleaned: "Intervalo 16-21.", raw: "intervalo 16 -\(separator)20", vocabulary: []))
        #expect(!CleanupGuard.preservesProtectedContent(cleaned: "Intervalo 20-16.", raw: "intervalo 16 -\(separator)20", vocabulary: []))
        #expect(!CleanupGuard.preservesProtectedContent(cleaned: "Valores 16 20.", raw: "valores 16\(separator)-20", vocabulary: []))
        #expect(!CleanupGuard.preservesProtectedContent(cleaned: "Valores 16 20.", raw: "valores 16\(separator)+20", vocabulary: []))
    }

    @Test(arguments: [
        ("valor - dieciséis", "Valor 16."),
        ("sube dieciséis  %", "Sube 16.")
    ])
    func rejectsReportedSeparatedMarkers(raw: String, cleaned: String) {
        #expect(!CleanupGuard.preservesProtectedContent(cleaned: cleaned, raw: raw, vocabulary: []))
    }

    @Test(arguments: [" ", "  ", "\t", "\n"])
    func preservesMarkersAcrossWhitespace(separator: String) {
        for sign in ["-", "+"] {
            let raw = "valor \(sign)\(separator)dieciséis"
            let spacedDigits = "Valor \(sign)\(separator)16."
            #expect(CleanupGuard.preservesProtectedContent(cleaned: "Valor \(sign)16.", raw: raw, vocabulary: []))
            #expect(CleanupGuard.preservesProtectedContent(cleaned: spacedDigits, raw: raw, vocabulary: []))
            #expect(!CleanupGuard.preservesProtectedContent(cleaned: "Valor 16.", raw: raw, vocabulary: []))
            #expect(!CleanupGuard.preservesProtectedContent(cleaned: "Valor 16.", raw: spacedDigits, vocabulary: []))
        }
        for marker in ["%", "‰"] {
            let raw = "sube dieciséis\(separator)\(marker)"
            let spacedDigits = "Sube 16\(separator)\(marker)."
            #expect(CleanupGuard.preservesProtectedContent(cleaned: "Sube 16\(marker).", raw: raw, vocabulary: []))
            #expect(CleanupGuard.preservesProtectedContent(cleaned: spacedDigits, raw: raw, vocabulary: []))
            #expect(!CleanupGuard.preservesProtectedContent(cleaned: "Sube 16.", raw: raw, vocabulary: []))
            #expect(!CleanupGuard.preservesProtectedContent(cleaned: "Sube 16.", raw: spacedDigits, vocabulary: []))
        }
    }

    @Test(arguments: [
        ("necesito treinta y dos unidades", "Necesito 32 unidades."),
        ("necesito dieciséis unidades", "Necesito 16 unidades."),
        ("necesito 1 unidad", "Necesito una unidad.")
    ])
    func permitsReportedNumericEquivalences(raw: String, cleaned: String) {
        #expect(CleanupGuard.preservesProtectedContent(cleaned: cleaned, raw: raw, vocabulary: []))
    }

    @Test(arguments: [
        ("necesito 32 unidades", "Necesito treinta y dos unidades."),
        ("necesito 16 unidades", "Necesito dieciséis unidades."),
        ("necesito una unidad", "Necesito 1 unidad."),
        ("necesito veintidós unidades", "Necesito 22 unidades."),
        ("son noventa y nueve unidades", "Son 99 unidades."),
        ("treinta y dos, cuarenta y tres", "32, 43."),
        ("son treinta y una unidades", "Son 31 unidades."),
        ("valor -dieciséis", "Valor -16."),
        ("sube dieciséis %", "Sube 16%."),
        ("necesito doscientos mil elementos", "Necesito doscientos mil elementos."),
        ("elige una opción", "Elige una opción."),
        ("10 30", "10:30"),
        ("fecha 12 05 2026", "Fecha 12/05/2026.")
    ])
    func permitsBoundedNumericFormatting(raw: String, cleaned: String) {
        #expect(CleanupGuard.preservesProtectedContent(cleaned: cleaned, raw: raw, vocabulary: []))
    }

    @Test(arguments: [
        ("necesito treinta y dos unidades", "Necesito 30 y 2 unidades."),
        ("necesito dieciséis unidades", "Necesito 17 unidades."),
        ("necesito 1 unidad", "Necesito unidad."),
        ("necesito unidad", "Necesito una unidad."),
        ("necesito una unidad", "Necesito 2 unidades."),
        ("necesito una unidad", "Necesito unidad."),
        ("necesito unidades", "Necesito 1 unidades."),
        ("elige una opción", "Elige 1 opción."),
        ("elige la opción", "Elige 1 opción."),
        ("treinta y dos, dieciséis", "16, 32."),
        ("treinta y dos, treinta y dos", "32."),
        ("valor -dieciséis", "Valor 16."),
        ("valor +dieciséis", "Valor 16."),
        ("sube dieciséis %", "Sube 16."),
        ("sube dieciséis ‰", "Sube 16%."),
        ("necesito doscientos elementos", "Necesito elementos."),
        ("necesito doscientos elementos", "Necesito trescientos elementos."),
        ("necesito dos mil elementos", "Necesito 2 elementos."),
        ("necesito dos mil elementos", "Necesito 2 1000 elementos."),
        ("necesito treinta y veinte elementos", "Necesito 50 elementos."),
        ("necesito one item", "Necesito item."),
        ("necesito ciento una unidades", "Necesito ciento unidades."),
        ("necesito un millón de unidades", "Necesito millón de unidades."),
        ("necesito dos y una unidad", "Necesito dos y unidad."),
        ("sin dieciséis unidades", "Con 16 unidades."),
        ("abre /tmp/dieciseis.txt", "Abre /tmp/16.txt."),
        ("visita https://example.com/dieciseis", "Visita https://example.com/16."),
        ("usa lote_16", "Usa lote_17.")
    ])
    func rejectsChangedOrAmbiguousNumerals(raw: String, cleaned: String) {
        #expect(!CleanupGuard.preservesProtectedContent(cleaned: cleaned, raw: raw, vocabulary: []))
    }

    @Test(arguments: [
        ("eh bueno tenemos 12 tareas", "Tenemos 12 tareas."),
        ("hola como estas", "Hola, ¿cómo estás?"),
        ("eh eh mm", ""),
        ("usa post gres para esto", "Usa PostgreSQL para esto."),
        ("visita https://example.com/api y abre /tmp/datos.json", "Visita https://example.com/api y abre /tmp/datos.json."),
        ("no quiero borrar esto", "No quiero borrar esto."),
        ("I don't want this", "I don’t want this."),
        ("I cannot delete this", "I can't delete this."),
        ("I can’t delete this", "I cannot delete this."),
        ("usa userID y apiKey", "Usa userID y apiKey."),
        ("usa el identificador", "Usa el userID."),
        // Limpiezas legítimas que el filtro rechazaba (2026-11-13): cambia la grafía, no el contenido.
        ("mándaselo a juan no perdón a marta mañana por la mañana", "Mándaselo a Marta mañana por la mañana."),
        ("lo vemos el lunes ¿no? y cerramos", "Lo vemos el lunes y cerramos."),
        ("necesito veinte unidades para el lunes", "Necesito 20 unidades para el lunes."),
        ("tengo 3 reuniones hoy", "Tengo tres reuniones hoy."),
        ("son 1000 euros al mes", "Son 1.000 euros al mes."),
        ("sube un 5 % cada año", "Sube un 5% cada año."),
        ("quedamos a las 10 30 en la oficina", "Quedamos a las 10:30 en la oficina."),
        ("mide 2,5 metros", "Mide 2.5 metros."),
        ("lo probé en el iphone y en mac os", "Lo probé en el iPhone y en macOS."),
        ("hicimos fine tuning del modelo on device", "Hicimos fine-tuning del modelo on-device."),
        ("va bien en el m1 pro", "Va bien en el M1 Pro."),
        ("compara gpt 4 con claude", "Compara GPT-4 con Claude.")
    ])
    func permitsEditing(raw: String, cleaned: String) {
        #expect(CleanupGuard.preservesProtectedContent(cleaned: cleaned, raw: raw, vocabulary: ["PostgreSQL", "userID"], locale: Locale(identifier: "es-ES")))
    }

    @Test(arguments: [
        ("hay 12 tareas", "Hay 13 tareas."),
        ("hay 12 tareas", "Hay tareas."),
        ("hay tareas", "Hay 12 tareas."),
        ("envía 12 y 24", "Envía 24 y 12."),
        ("12 12", "12"),
        ("valor -2.5", "Valor 2.5."),
        ("valor 1e3", "Valor 1e4."),
        ("abre SSH://host/ruta", "Abre HTTPS://host/ruta."),
        ("usa ABC123", "Usa ABC456."),
        ("no borres esto", "Borra esto."),
        ("borra esto", "No borres esto."),
        ("never delete this", "Delete this."),
        ("sans supprimer", "supprimer"),
        ("nicht löschen", "löschen"),
        ("senza cancellare", "cancellare"),
        ("não apagar", "apagar"),
        ("abre /tmp/source.txt", "Abre /tmp/target.txt."),
        ("visita https://example.com", "Visita https://other.com."),
        ("usa user_id", "Usa account_id."),
        ("usa getUser", "Usa getAdmin."),
        ("usa userID", "Usa accountID."),
        ("usa userID", "Usa userid."),
        ("cannot delete this", "can delete this"),
        ("I can’t delete this", "I can delete this"),
        ("usa el valor", "Usa new_value."),
        ("esto tiene varias instrucciones que deben mantenerse completas sin resumen", "Esto tiene instrucciones."),
        ("haz todo esto", ""),
        // La tolerancia de grafía no abre la puerta a cambiar el valor ni el sentido.
        ("necesito veinte unidades", "Necesito 30 unidades."),
        ("son 1000 euros", "Son 10.000 euros."),
        ("quedamos a las 10 30", "Quedamos a las 10:45."),
        ("no perdón no lo borres", "Bórralo."),
        ("va bien en el m1 pro", "Va bien en el M2 Pro."),
        ("lo probé en el iphone", "Lo probé en el iPad.")
    ])
    func rejectsProtectedChanges(raw: String, cleaned: String) {
        #expect(!CleanupGuard.preservesProtectedContent(cleaned: cleaned, raw: raw, vocabulary: []))
    }
}
