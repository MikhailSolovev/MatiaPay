import Foundation

/// The machine-readable zone of a passport or an identity card (ICAO 9303), read and checked.
public struct MRZ: Sendable, Equatable {
  public enum Format: Sendable, Equatable {
    /// Identity card, 3 lines of 30.
    case td1
    /// Older identity card, 2 lines of 36.
    case td2
    /// Passport, 2 lines of 44.
    case td3
  }

  public let format: Format
  /// Cleaned lines: only A-Z, 0-9 and "<", each of the format's length.
  public let lines: [String]
  /// First letter of the document code: P passport; I, A, C identity card.
  public let documentType: String
  /// Issuing state, three letters (fewer for e.g. "D" of Germany).
  public let country: String
  public let number: String
  /// YYMMDD.
  public let birthDate: String
  /// The last valid day, YYMMDD.
  public let expiry: String
  public let surname: String
  public let givenNames: String

  public init(
    format: Format, lines: [String], documentType: String, country: String, number: String,
    birthDate: String, expiry: String, surname: String, givenNames: String
  ) {
    self.format = format
    self.lines = lines
    self.documentType = documentType
    self.country = country
    self.number = number
    self.birthDate = birthDate
    self.expiry = expiry
    self.surname = surname
    self.givenNames = givenNames
  }

  /// `SubmitIdDocumentRequest.mrz`: the lines joined by "\n", nothing else.
  public var wireString: String { lines.joined(separator: "\n") }

  /// The backend's own rule: both are YYMMDD of this century, compared as text. `today` is YYMMDD.
  public func isExpired(today: String) -> Bool { expiry < today }
}

public enum MRZReader {
  /// Finds a valid zone in the text lines Vision recognised, given top to bottom. nil when there is none
  /// (yet): the next camera frame may read better.
  ///
  /// A zone is returned only when EVERY check digit matches (number, birth date, expiry, optional data,
  /// composite), which is stricter than the backend, and only for the documents the backend takes
  /// (type P, I, A or C, document number of at most 9 characters).
  public static func read(_ ocrLines: [String]) -> MRZ? {
    let lines = ocrLines.map(clean).filter { $0.count >= 28 }
    for start in lines.indices {
      if start + 2 < lines.count, let found = td1(lines[start], lines[start + 1], lines[start + 2]) { return found }
      if start + 1 < lines.count {
        if let found = twoLines(lines[start], lines[start + 1], length: 44, format: .td3) { return found }
        if let found = twoLines(lines[start], lines[start + 1], length: 36, format: .td2) { return found }
      }
    }
    return nil
  }

  /// The check digit of ICAO 9303: values times 7, 3, 1, 7, 3, 1, ..., summed, modulo 10. "<" counts as 0.
  public static func checkDigit(_ field: some StringProtocol) -> Character {
    let weights = [7, 3, 1]
    var sum = 0
    for (i, character) in field.utf8.enumerated() {
      switch character {
      case UInt8(ascii: "0")...UInt8(ascii: "9"): sum += Int(character - UInt8(ascii: "0")) * weights[i % 3]
      case UInt8(ascii: "A")...UInt8(ascii: "Z"): sum += Int(character - UInt8(ascii: "A") + 10) * weights[i % 3]
      default: break
      }
    }
    return Character(String(sum % 10))
  }

  /// What OCR returns for one printed line, made into zone characters: upper case, no spaces, no accents
  /// (a zone prints A-Z only; Vision was seen to read "ANNA" as "ANNĄ"), the look-alikes of "<" replaced.
  /// Anything else that is not A-Z, 0-9 or "<" stays and fails the line later.
  static func clean(_ line: String) -> String {
    var text = line.folding(options: [.diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX")).uppercased()
    for (wrong, right) in [("«", "<<"), ("‹", "<"), ("〈", "<"), ("≤", "<"), ("⟨", "<")] {
      text = text.replacingOccurrences(of: wrong, with: right)
    }
    return String(text.unicodeScalars.filter { !$0.properties.isWhitespace })
  }

  // MARK: - Formats

  private static func td1(_ first: String, _ second: String, _ third: String) -> MRZ? {
    guard var l1 = chars(first, 30), var l2 = chars(second, 30), let l3 = nameLine(third, 30) else { return nil }
    letters(&l1, 0..<5); digits(&l1, 14..<15)
    digits(&l2, 0..<7); letters(&l2, 7..<8); digits(&l2, 8..<15); letters(&l2, 15..<18); digits(&l2, 29..<30)

    let composite = l1[5..<30] + l2[0..<7] + l2[8..<15] + l2[18..<29]
    guard matches(l1[5..<15]), matches(l2[0..<7]), matches(l2[8..<15]), checkDigit(String(composite)) == l2[29] else { return nil }
    return build(.td1, lines: [l1, l2, l3], code: l1, number: l1[5..<14], birth: l2[0..<6], expiry: l2[8..<14], names: l3[...])
  }

  private static func twoLines(_ first: String, _ second: String, length: Int, format: MRZ.Format) -> MRZ? {
    guard let l1 = nameLine(first, length), var l2 = chars(second, length) else { return nil }
    digits(&l2, 9..<10); letters(&l2, 10..<13); digits(&l2, 13..<20); letters(&l2, 20..<21); digits(&l2, 21..<28)
    digits(&l2, (length - 1)..<length)
    if format == .td3 {
      // The personal number's own check digit; "<" when the field is empty.
      digits(&l2, 42..<43)
      guard matches(l2[28..<43]) || (l2[42] == "<" && l2[28..<42].allSatisfy { $0 == "<" }) else { return nil }
    }

    let composite = l2[0..<10] + l2[13..<20] + l2[21..<(length - 1)]
    guard matches(l2[0..<10]), matches(l2[13..<20]), matches(l2[21..<28]), checkDigit(String(composite)) == l2[length - 1] else { return nil }
    return build(format, lines: [l1, l2], code: l1, number: l2[0..<9], birth: l2[13..<19], expiry: l2[21..<27], names: l1[5...])
  }

  private static func build(
    _ format: MRZ.Format, lines: [[Character]], code: [Character], number: ArraySlice<Character>,
    birth: ArraySlice<Character>, expiry: ArraySlice<Character>, names: ArraySlice<Character>
  ) -> MRZ? {
    // The documents the backend takes (mrz.go: documentTypes).
    guard "PIAC".contains(code[0]) else { return nil }
    let trimmed = String(names).replacingOccurrences(of: "<+$", with: "", options: .regularExpression)
    let parts = trimmed.components(separatedBy: "<<")
    return MRZ(
      format: format,
      lines: lines.map { String($0) },
      documentType: String(code[0]),
      country: String(code[2..<5]).replacingOccurrences(of: "<", with: ""),
      number: String(number).replacingOccurrences(of: "<", with: ""),
      birthDate: String(birth),
      expiry: String(expiry),
      surname: parts[0].replacingOccurrences(of: "<", with: " "),
      givenNames: parts.dropFirst().joined(separator: " ").replacingOccurrences(of: "<", with: " ")
    )
  }

  // MARK: - Characters

  private static let allowed = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789<")

  /// The line as characters when it has exactly `length` of the zone's characters.
  private static func chars(_ line: String, _ length: Int) -> [Character]? {
    let characters = Array(line)
    return characters.count == length && characters.allSatisfy(allowed.contains) ? characters : nil
  }

  /// A line of names has no check digit and ends in a run of "<" that OCR often reads one short or one long:
  /// pad or cut that run to the length. Digits read inside it are turned back into letters.
  private static func nameLine(_ line: String, _ length: Int) -> [Character]? {
    var characters = Array(line)
    if characters.count != length {
      guard abs(characters.count - length) <= 2, characters.last == "<" else { return nil }
      while characters.count > length, characters.last == "<" { characters.removeLast() }
      characters += Array(repeating: "<", count: max(0, length - characters.count))
    }
    guard characters.count == length, characters.allSatisfy(allowed.contains) else { return nil }
    // Position 1 may be "<"; the rest of a name line holds letters and "<" only.
    letters(&characters, 0..<length)
    return characters
  }

  /// The last character of the field is the check digit of the ones before it.
  private static func matches(_ field: ArraySlice<Character>) -> Bool {
    checkDigit(String(field.dropLast())) == field.last
  }

  /// Where the zone can only hold digits, a letter is an OCR slip: O for 0, I for 1, and so on.
  private static func digits(_ line: inout [Character], _ range: Range<Int>) {
    let fixes: [Character: Character] = ["O": "0", "Q": "0", "D": "0", "I": "1", "L": "1", "Z": "2", "S": "5", "G": "6", "B": "8"]
    for i in range { line[i] = fixes[line[i]] ?? line[i] }
  }

  /// Where the zone can only hold letters, a digit is an OCR slip.
  private static func letters(_ line: inout [Character], _ range: Range<Int>) {
    let fixes: [Character: Character] = ["0": "O", "1": "I", "2": "Z", "5": "S", "6": "G", "8": "B"]
    for i in range { line[i] = fixes[line[i]] ?? line[i] }
  }
}

/// A zone is trusted when two camera frames in a row read the same: names have no check digit.
public struct MRZStabiliser: Sendable {
  private var last: String?

  public init() {}

  /// Returns the zone the second time in a row it is read the same.
  public mutating func feed(_ mrz: MRZ?) -> MRZ? {
    defer { last = mrz?.wireString }
    return mrz != nil && mrz?.wireString == last ? mrz : nil
  }
}
