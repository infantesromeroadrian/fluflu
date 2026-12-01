import Foundation

/// Comprobaciones deterministas sobre lo que devuelve un modelo de limpieza. Un modelo puede
/// tirar un dictado o cambiarle el sentido sin avisar (con el de Apple se vio «al inglés» → «al
/// español» y «vale» → «VALOR», 2026-10-19); estas reglas no dependen del modelo y, ante la duda,
/// prefieren el texto bruto, que es la dirección segura.
nonisolated enum CleanupGuard {
    /// Sonidos de relleno que justifican devolver vacío. Solo vocalizaciones: «vale» o «bueno»
    /// pueden ser la respuesta entera que se quería dictar.
    static let fillerSounds: Set<String> = ["eh", "ehh", "eeh", "em", "emm", "mm", "mmm", "hm", "hmm", "ah", "uh", "um", "uhm"]

    /// Muletillas que la limpieza quita con razón; no cuentan como contenido perdido.
    static let discourseFillers: Set<String> = fillerSounds.union(["bueno", "pues", "vale", "o", "sea", "este", "like", "you", "know"])
    /// Una rectificación («a Juan, no, perdón, a Marta») quita unas pocas palabras; quitar más que esto,
    /// o quedarse con menos del 60 % de lo dictado, es resumir o tirar una parte («traduce al inglés…»).
    static let maxMissingWords = 3
    static let maxMissingFraction = 0.2
    static let minKeptFraction = 0.6

    /// Palabras y números del texto en orden, sin mayúsculas ni acentos.
    static func words(_ text: String) -> [String] {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        return folded.split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    static func tokens(_ text: String) -> Set<String> {
        Set(words(text))
    }

    static func isOnlyFillerSounds(_ text: String) -> Bool {
        tokens(text).isSubset(of: fillerSounds)
    }

    /// Términos de la salida que no estaban en el dictado ni en el vocabulario. Limpiar solo quita
    /// palabras, corrige puntuación, mayúsculas y acentos, y acerca grafías al vocabulario; una
    /// palabra o cifra nueva significa que el modelo ha reescrito el contenido.
    static func inventedTerms(cleaned: String, raw: String, vocabulary: [String]) -> Set<String> {
        tokens(cleaned)
            .subtracting(tokens(raw))
            .subtracting(vocabulary.flatMap { tokens($0) })
    }

    /// `true` si la limpieza quitó contenido además de muletillas y rectificaciones. Umbrales probados
    /// el 2026-10-19 con salidas reales del modelo de Apple: aceptan las rectificaciones y rechazan una
    /// orden quitada y un resumen. Un falso positivo solo acaba en el texto bruto.
    static func lostContent(cleaned: String, raw: String) -> Bool {
        let rawContent = words(raw).filter { !discourseFillers.contains($0) }
        guard !rawContent.isEmpty else { return false }
        let kept = words(cleaned).filter { !discourseFillers.contains($0) }
        let missing = Set(rawContent).subtracting(kept)
        let missingLimit = max(maxMissingWords, Int(maxMissingFraction * Double(Set(rawContent).count)))
        return missing.count > missingLimit || Double(kept.count) < minKeptFraction * Double(rawContent.count)
    }

    /// Barrera acotada para Ollama, no una prueba de equivalencia semántica. No aplica la regla
    /// de «cada palabra nueva es inventada»: acepta edición gramatical y vocabulario autorizado.
    /// Protege el valor de las cifras, las negaciones y los literales, no su grafía: la limpieza
    /// existe para escribir «20», «1.000», «iPhone» o «fine-tuning» donde se dictó otra forma, y
    /// rechazarlo pegaba el texto bruto con un aviso de fallo en dictados correctos (2026-11-13).
    static func preservesProtectedContent(cleaned: String, raw: String, vocabulary: [String], locale: Locale? = nil) -> Bool {
        if cleaned.isEmpty { return isOnlyFillerSounds(raw) }
        let source = folded(raw)
        let result = folded(cleaned)
        let sourceNumbers = numberSpans(in: source, locale: locale)
        let resultNumbers = numberSpans(in: result, locale: locale)
        guard sourceNumbers.flatMap(\.values) == resultNumbers.flatMap(\.values) else { return false }
        guard preservesNegations(cleaned: cleaned, raw: raw) else { return false }
        guard preservesLiterals(cleaned: cleaned, raw: raw, vocabulary: vocabulary) else { return false }
        let content = contentWords(source, numbers: sourceNumbers).filter { !discourseFillers.contains($0) }
        let remaining = contentWords(result, numbers: resultNumbers).filter { !discourseFillers.contains($0) }
        guard !content.isEmpty else { return true }
        // Cuenta ocurrencias, no solo términos únicos: tampoco permite truncar repeticiones largas.
        return Double(remaining.count) >= minKeptFraction * Double(content.count)
    }

    // MARK: Cifras

    private static let numberPattern = #"(?:(?<![\p{L}\p{N}_])(?:[+−-]\s*)?\d+(?:[.,:/\u00A0\u202F-]\d+)*|(?:[+−-]\s*)?[.,]\d+)(?:[eE][+-]?\d+)?(?:\s*[%‰])?"#
    /// Cardinales españoles hasta 99; cien y mil solo aislados. Las formas inglesas existentes
    /// se conservan, sin intentar interpretar su gramática compuesta.
    private static let spelledNumbers: [String: String] = [
        "cero": "0", "dos": "2", "tres": "3", "cuatro": "4", "cinco": "5", "seis": "6", "siete": "7",
        "ocho": "8", "nueve": "9", "diez": "10", "once": "11", "doce": "12", "trece": "13",
        "catorce": "14", "quince": "15", "dieciseis": "16", "diecisiete": "17", "dieciocho": "18",
        "diecinueve": "19", "veinte": "20", "veintiuno": "21", "veintiun": "21", "veintiuna": "21",
        "veintidos": "22", "veintitres": "23", "veinticuatro": "24", "veinticinco": "25",
        "veintiseis": "26", "veintisiete": "27", "veintiocho": "28", "veintinueve": "29",
        "uno": "1", "un": "1", "una": "1", "treinta": "30", "cuarenta": "40",
        "cincuenta": "50", "sesenta": "60", "setenta": "70", "ochenta": "80", "noventa": "90",
        "cien": "100", "mil": "1000",
        "zero": "0", "two": "2", "three": "3", "four": "4", "five": "5", "six": "6", "seven": "7",
        "eight": "8", "nine": "9", "ten": "10", "eleven": "11", "twelve": "12", "twenty": "20",
        "thirty": "30", "forty": "40", "fifty": "50", "sixty": "60", "seventy": "70", "eighty": "80",
        "ninety": "90",
    ]

    private static let spanishTens: Set<String> = ["treinta", "cuarenta", "cincuenta", "sesenta", "setenta", "ochenta", "noventa"]
    private static let spanishUnits: Set<String> = ["un", "uno", "una", "dos", "tres", "cuatro", "cinco", "seis", "siete", "ocho", "nueve"]
    /// Reconocidos como numéricos pero no convertidos: nunca se pierden silenciosamente.
    /// Las magnitudes compuestas y los ordinales exigen conservar su expresión literal.
    private static let opaqueNumbers: Set<String> = [
        "ciento", "cientos", "doscientos", "doscientas", "trescientos", "trescientas", "cuatrocientos", "cuatrocientas",
        "quinientos", "quinientas", "seiscientos", "seiscientas", "setecientos", "setecientas",
        "ochocientos", "ochocientas", "novecientos", "novecientas", "miles", "millon", "millones", "billon", "billones",
        "trillon", "trillones", "primero", "primera", "segundo", "segunda", "tercero", "tercera",
        "one", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen",
        "hundred", "thousand", "million", "billion"
    ]

    private struct NumberSpan {
        let range: NSRange
        let values: [String]
    }

    private static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    /// Una expresión numérica ocupa una unidad de contenido a ambos lados: escribir «32» no
    /// resume las tres palabras de «treinta y dos».
    private static func contentWords(_ text: String, numbers: [NumberSpan]) -> [String] {
        let normalized = NSMutableString(string: text)
        for span in numbers.reversed() {
            normalized.replaceCharacters(in: span.range, with: " " + Array(repeating: "numero", count: span.values.count).joined(separator: " ") + " ")
        }
        return words(normalized as String)
    }

    private static func numberSpans(in text: String, locale: Locale?) -> [NumberSpan] {
        let source = text as NSString
        func ranges(_ pattern: String) -> [NSRange] {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
            return regex.matches(in: text, range: NSRange(location: 0, length: source.length)).map(\.range)
        }
        var spans = ranges(numberPattern).map { NumberSpan(range: $0, values: canonicalNumber(source.substring(with: $0), locale: locale)) }
        let terms = Set(spelledNumbers.keys).union(opaqueNumbers).sorted().joined(separator: "|")
        let candidates = ranges("(?<![\\p{L}\\p{N}_])(?:" + terms + ")(?![\\p{L}\\p{N}_])")
        let numerals = candidates.enumerated().compactMap { index, range -> NSRange? in
            let word = source.substring(with: range)
            guard word == "un" || word == "una" else { return range }
            // Artículos solo donde la cantidad resulta explícita: «una unidad», o dentro de 31–99.
            let suffix = source.substring(from: NSMaxRange(range))
            if suffix.range(of: #"^\s+unidad\b"#, options: .regularExpression) != nil { return range }
            // En un compuesto no admitido («ciento una») el artículo pertenece al número;
            // se retiene en su firma literal, aunque no sepamos convertir el compuesto.
            for neighbor in [index - 1, index + 1] where candidates.indices.contains(neighbor) {
                let other = candidates[neighbor]
                let left = neighbor < index ? other : range
                let right = neighbor < index ? range : other
                let gap = source.substring(with: NSRange(location: NSMaxRange(left), length: right.location - NSMaxRange(left)))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if gap.isEmpty || gap == "y" { return range }
            }
            return nil
        }
        var index = 0
        while index < numerals.count {
            let start = index
            var end = index
            while end + 1 < numerals.count {
                let gap = source.substring(with: NSRange(location: NSMaxRange(numerals[end]), length: numerals[end + 1].location - NSMaxRange(numerals[end])))
                let separator = gap.trimmingCharacters(in: .whitespacesAndNewlines)
                guard separator.isEmpty || separator == "y" else { break }
                end += 1
            }
            let range = NSRange(location: numerals[start].location, length: NSMaxRange(numerals[end]) - numerals[start].location)
            let expression = source.substring(with: range)
            let parts = words(expression)
            let value: String
            if start == end, let number = spelledNumbers[expression] {
                value = number
            } else if parts.count == 3, spanishTens.contains(parts[0]), parts[1] == "y", spanishUnits.contains(parts[2]),
                      let tens = spelledNumbers[parts[0]].flatMap(Int.init), let units = spelledNumbers[parts[2]].flatMap(Int.init) {
                value = String(tens + units)
            } else {
                value = "literal:" + parts.joined(separator: " ")
            }
            var protectedRange = range
            var protectedValue = value
            // El espaciado no puede borrar un signo ni un marcador de porcentaje.
            let prefix = source.substring(to: range.location)
            if let signRange = prefix.range(of: #"[+-]\s*$"#, options: .regularExpression) {
                let sign = String(prefix[signRange])
                let length = (sign as NSString).length
                protectedRange.location -= length
                protectedRange.length += length
                protectedValue = sign.filter { !$0.isWhitespace } + protectedValue
            }
            let suffix = source.substring(from: NSMaxRange(range))
            if let percent = suffix.range(of: #"^\s*[%‰]"#, options: .regularExpression) {
                let marker = String(suffix[percent])
                protectedRange.length += (marker as NSString).length
                protectedValue += marker.filter { !$0.isWhitespace }
            }
            spans.append(NumberSpan(range: protectedRange, values: [protectedValue]))
            index = end + 1
        }
        let ordered = spans.sorted { $0.range.location < $1.range.location }
        return ordered.enumerated().map { index, span in
            guard index > 0, span.values.first?.hasPrefix("-") == true else { return span }
            let previousEnd = NSMaxRange(ordered[index - 1].range)
            let gap = source.substring(with: NSRange(location: previousEnd, length: span.range.location - previousEnd))
            let literal = source.substring(with: span.range)
            // Solo el guion separado a ambos lados normaliza un rango («16 - 20» → «16-20»).
            // «16 -20» sigue siendo ambiguo: conservamos el signo. Una coma, «y» u otro
            // guion también lo mantienen: «16, - 20», «16 y - 20», «16 - - 20».
            guard !gap.isEmpty, gap.allSatisfy(\.isWhitespace), literal.first == "-",
                  literal.dropFirst().first?.isWhitespace == true else { return span }
            var values = span.values
            values[0].removeFirst()
            return NumberSpan(range: span.range, values: values)
        }
    }

    /// Solo se elimina la agrupación de miles propia del idioma de la transcripción.
    /// Los signos y exponentes se conservan; los grupos de fechas y horas mantienen el orden.
    private static func canonicalNumber(_ literal: String, locale: Locale?) -> [String] {
        var number = literal.replacingOccurrences(of: "−", with: "-")
            .replacingOccurrences(of: #"(?<=[+-])\s+|\s+(?=[%‰])"#, with: "", options: .regularExpression)
        let sign = number.first == "+" || number.first == "-" ? String(number.removeFirst()) : ""
        let marker = number.last == "%" || number.last == "‰" ? String(number.removeLast()) : ""
        // El signo del exponente no separa dos cantidades.
        let parts = number.contains("e") ? [number] : number.components(separatedBy: CharacterSet(charactersIn: ":/-"))
        var values = parts.map { canonicalMagnitude($0, locale: locale) }
        values[0] = sign + values[0]
        values[values.count - 1] += marker
        return values
    }

    private static func canonicalMagnitude(_ number: String, locale: Locale?) -> String {
        guard number.contains(where: { ".,\u{00a0}\u{202f}".contains($0) }) else { return number }
        let decimal = locale?.decimalSeparator
        if number.first == "." || number.first == "," {
            // «,5» solo admite el cero inicial implícito si el idioma reconoce ese separador.
            return number.first.map(String.init) == decimal ? "0." + number.dropFirst() : "literal:" + number
        }
        if let grouping = locale?.groupingSeparator, let decimal, number.contains(grouping) {
            let group = NSRegularExpression.escapedPattern(for: grouping)
            let point = NSRegularExpression.escapedPattern(for: decimal)
            let pattern = #"^[1-9]\d{0,2}(?:"# + group + #"\d{3})+(?:"# + point + #"\d+)?$"#
            if number.range(of: pattern, options: .regularExpression) != nil {
                return number.replacingOccurrences(of: grouping, with: "").replacingOccurrences(of: decimal, with: ".")
            }
        }
        // Un separador único es decimal si no parece una agrupación de miles o coincide con el
        // decimal del idioma. La marca literal evita equiparar grafías dudosas, incluidas las mixtas.
        if number.range(of: #"^\d+[.,]\d+(?:e[+-]?\d+)?$"#, options: .regularExpression) != nil {
            if number.range(of: #"^\d{1,3}[.,]\d{3}(?:e[+-]?\d+)?$"#, options: .regularExpression) == nil
                || decimal.map(number.contains) == true {
                return number.replacingOccurrences(of: ",", with: ".")
            }
        }
        return "literal:" + number
    }

    // MARK: Negaciones

    private static let negations: Set<String> = ["no", "not", "never", "neither", "nor", "without", "n't", "nunca", "jamás", "jamas", "ni", "sin", "tampoco", "non", "pas", "nicht", "kein", "sem", "não", "nao", "sans", "rien", "jamais", "aucun", "aucune", "personne", "ohne", "niemals", "keine", "keinen", "keinem", "keiner", "mai", "senza", "niente", "nessuno", "nunca", "nem"]
    /// Un «no» que rectifica («a Juan, no, perdón, a Marta») o que cierra una pregunta («¿no?») no
    /// niega nada: el prompt pide aplicar la rectificación y quitarlo es el resultado esperado.
    private static let correctionMarkers = #"(?i)\bo sea,? no\b|\bno,? (?:perd[oó]n|perdona|mejor|espera|quiero decir|sorry|wait|i mean)\b|¿?\bno\?"#

    private static func negativeWords(_ text: String) -> [String] {
        let expanded = text.replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: "n't", with: " not", options: .caseInsensitive)
            .replacingOccurrences(of: #"\bcannot\b"#, with: "can not", options: [.regularExpression, .caseInsensitive])
        return words(expanded).filter { negations.contains($0) }.sorted()
    }

    private static func preservesNegations(cleaned: String, raw: String) -> Bool {
        let kept = negativeWords(cleaned)
        if kept == negativeWords(raw) { return true }
        let withoutMarkers = raw.replacingOccurrences(of: correctionMarkers, with: " ", options: .regularExpression)
        return withoutMarkers != raw && kept == negativeWords(withoutMarkers)
    }

    // MARK: Literales

    // URLs, rutas, nombres de archivo e identificadores explícitos. La puntuación terminal
    // queda fuera; mayúsculas en prosa siguen siendo libres, dentro de un literal no.
    private static let literalPattern = #"(?i:[a-z][a-z0-9+.-]*://[^\s<>"`]+)|(?:~/|/|\./|\.\./)[^\s<>"`]+|\b[\p{L}_][\p{L}\p{N}_]*_[\p{L}\p{N}_]+\b|\b[\p{L}\p{N}_-]+\.[\p{L}][\p{L}\p{N}]{0,9}\b|\b[a-z]+[A-Z][a-zA-Z0-9]*\b|\b[\p{L}_][\p{L}\p{N}_]*\d[\p{L}\p{N}_]*\b|\b[\p{L}][\p{L}\p{N}]*-[\p{L}\p{N}-]+\b|`[^`]+`"#

    private static func protectedLiterals(_ text: String) -> [String] {
        matches(literalPattern, in: text).map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!?)]}")) }.sorted()
    }

    /// Solo letras y cifras, sin mayúsculas ni acentos: la forma en que se dijo, sin su grafía.
    private static func spoken(_ text: String) -> String {
        words(text).joined()
    }

    private static func preservesLiterals(cleaned: String, raw: String, vocabulary: [String]) -> Bool {
        var result = protectedLiterals(cleaned)
        for literal in protectedLiterals(raw) {
            // Un literal dictado en minúsculas no trae grafía que proteger («m1» → «M1»); uno con
            // mayúsculas propias («userID») debe llegar idéntico.
            let recasable = literal == literal.lowercased()
            guard let index = result.firstIndex(where: { recasable ? $0.lowercased() == literal : $0 == literal }) else { return false }
            result.remove(at: index)
        }
        // Lo que queda son literales nuevos: se admiten los del vocabulario y los que solo reescriben
        // palabras dictadas («iphone» → «iPhone», «fine tuning» → «fine-tuning»).
        let authorized = Set(vocabulary.flatMap { protectedLiterals($0) })
        let dictated = spoken(raw)
        return result.allSatisfy { authorized.contains($0) || dictated.contains(spoken($0)) }
    }

    private static func matches(_ pattern: String, in text: String) -> [String] {
        guard let expression = try? NSRegularExpression(pattern: pattern) else { return [] }
        return expression.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap {
            Range($0.range, in: text).map { String(text[$0]) }
        }
    }

}
