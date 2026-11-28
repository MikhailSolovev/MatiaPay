import CaptureCore
import Foundation
import Testing

/// The specimens of ICAO 9303 parts 4, 5 and 6: the same ones the Go parser is tested with (mrz_test.go).
enum Specimen {
  static let td3 = ["P<UTOERIKSSON<<ANNA<MARIA<<<<<<<<<<<<<<<<<<<", "L898902C36UTO7408122F1204159ZE184226B<<<<<10"]
  static let td1 = ["I<UTOD231458907<<<<<<<<<<<<<<<", "7408122F1204159UTO<<<<<<<<<<<6", "ERIKSSON<<ANNA<MARIA<<<<<<<<<<"]
  static let td2 = ["I<UTOERIKSSON<<ANNA<MARIA<<<<<<<<<<<", "D231458907UTO7408122F1204159<<<<<<<6"]
}

@Suite struct MRZTests {
  @Test func checkDigits() {
    #expect(MRZReader.checkDigit("L898902C3") == "6")
    #expect(MRZReader.checkDigit("740812") == "2")
    #expect(MRZReader.checkDigit("120415") == "9")
    #expect(MRZReader.checkDigit("ZE184226B<<<<<") == "1")
    #expect(MRZReader.checkDigit("D23145890") == "7")
    #expect(MRZReader.checkDigit("<<<<<<<<<<<<<<") == "0")
  }

  @Test func passport() throws {
    let mrz = try #require(MRZReader.read(Specimen.td3))
    #expect(mrz == MRZ(
      format: .td3, lines: Specimen.td3, documentType: "P", country: "UTO", number: "L898902C3",
      birthDate: "740812", expiry: "120415", surname: "ERIKSSON", givenNames: "ANNA MARIA"
    ))
    #expect(mrz.wireString == "P<UTOERIKSSON<<ANNA<MARIA<<<<<<<<<<<<<<<<<<<\nL898902C36UTO7408122F1204159ZE184226B<<<<<10")
  }

  @Test func identityCard() throws {
    let mrz = try #require(MRZReader.read(Specimen.td1))
    #expect(mrz == MRZ(
      format: .td1, lines: Specimen.td1, documentType: "I", country: "UTO", number: "D23145890",
      birthDate: "740812", expiry: "120415", surname: "ERIKSSON", givenNames: "ANNA MARIA"
    ))
  }

  @Test func identityCardOfTheOlderSize() throws {
    let mrz = try #require(MRZReader.read(Specimen.td2))
    #expect(mrz == MRZ(
      format: .td2, lines: Specimen.td2, documentType: "I", country: "UTO", number: "D23145890",
      birthDate: "740812", expiry: "120415", surname: "ERIKSSON", givenNames: "ANNA MARIA"
    ))
  }

  @Test func asVisionReturnsIt() throws {
    // Other text of the page around the zone, spaces inside it, lower case, guillemets for "<<",
    // the letter O for the digit 0 and the digit 0 for the letter O, a run of "<" one short and one long.
    let ocr = [
      "PASSPORT PASSEPORT", "Utopia", "ERIKSSON", "ANNA MARIA", "12 AUG/AOUT 74",
      "P<UT0ERIKSSON«ANNA<MARIA<<<<<<<<<<<<<<<<<<",
      "L898902C36UTO74O8122F12O4159ZE184226B<<<<<1O",
    ]
    #expect(try #require(MRZReader.read(ocr)).lines == Specimen.td3)

    // An accent Vision put on a letter (seen on a Mac: "ANNĄ"): the backend refuses such a line, so it is taken off.
    #expect(try #require(MRZReader.read(["P<UTOERIKSSON<<ANNĄ<MARIA<<<<<<<<<<<<<<<<<<<", Specimen.td3[1]])).lines == Specimen.td3)

    let card = [" i<uto d231458907 <<<<<<<<<<<<<<<", "7408122F1204159UT0<<<<<<<<<<<6 ", "ERIKSSON<<ANNA<MARIA<<<<<<<<<<<<"]
    #expect(try #require(MRZReader.read(card)).lines == Specimen.td1)
  }

  @Test func aMisreadCharacterIsRefused() {
    // One digit of the number, of the birth date, of the expiry date, of the personal number, of the composite.
    for (at, wrong) in [(6, "4"), (15, "5"), (23, "3"), (30, "7"), (43, "1")] as [(Int, Character)] {
      var line = Array(Specimen.td3[1])
      line[at] = wrong
      #expect(MRZReader.read([Specimen.td3[0], String(line)]) == nil, "position \(at)")
    }
    var card = Array(Specimen.td1[1])
    card[20] = "X" // optional data: only the composite check digit covers it
    #expect(MRZReader.read([Specimen.td1[0], String(card), Specimen.td1[2]]) == nil)
  }

  @Test func whatTheBackendDoesNotTakeIsRefused() {
    // A visa (document code V), though all its check digits match.
    #expect(MRZReader.read(["V<UTOERIKSSON<<ANNA<MARIA<<<<<<<<<<<<<<<<<<<", "L898902C36UTO7408122F1204159ZE184226B<<<<<10"]) == nil)
    // A line cut short, a character no zone has, nothing.
    #expect(MRZReader.read([Specimen.td3[0], "L898902C36UTO7408122F1204159"]) == nil)
    #expect(MRZReader.read(["P<UTOERIKSSON<<ANNA*MARIA<<<<<<<<<<<<<<<<<<<", Specimen.td3[1]]) == nil)
    #expect(MRZReader.read([]) == nil)
    // A document number longer than 9 characters: "<" where the check digit is (mrz.go has the same shortcut).
    #expect(MRZReader.read(["I<UTOD23145890<7349<<<<<<<<<<<", "7408122F1204159UTO<<<<<<<<<<<2", Specimen.td1[2]]) == nil)
  }

  @Test func expiry() throws {
    let mrz = try #require(MRZReader.read(Specimen.td3))
    #expect(!mrz.isExpired(today: "120415")) // the last valid day
    #expect(mrz.isExpired(today: "120416"))
    #expect(!mrz.isExpired(today: "091231"))
  }

  @Test func trustedWhenReadTwiceInARow() throws {
    let mrz = try #require(MRZReader.read(Specimen.td3))
    var other = Specimen.td3
    other[0] = "P<UTOERIKSSEN<<ANNA<MARIA<<<<<<<<<<<<<<<<<<<" // a name misread: no check digit catches it
    let misread = try #require(MRZReader.read(other))

    var stabiliser = MRZStabiliser()
    #expect(stabiliser.feed(mrz) == nil)
    #expect(stabiliser.feed(misread) == nil)
    #expect(stabiliser.feed(nil) == nil)
    #expect(stabiliser.feed(mrz) == nil)
    #expect(stabiliser.feed(mrz) == mrz)
  }

  /// Writes what the app would send, for crosscheck/mrz (the backend's own parser) to read.
  @Test func writesWireStringsForTheGoParser() throws {
    guard let out = ProcessInfo.processInfo.environment["MRZ_WIRE_OUT"] else { return }
    let wires = try [Specimen.td3, Specimen.td1, Specimen.td2].map { try #require(MRZReader.read($0)).wireString }
    try wires.joined(separator: "\n\n").write(toFile: out, atomically: false, encoding: .utf8)
  }
}
