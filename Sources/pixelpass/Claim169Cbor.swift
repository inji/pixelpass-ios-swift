import CoreFoundation
import Foundation
import SwiftCBOR

enum Claim169Cbor {
    private struct Field {
        let key: Int
        let name: String
    }

    private enum Container: UInt8 {
        case array = 0b100_00000
        case map = 0b101_00000
    }

    struct InvalidField: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    private static let face = "Face"
    private static let data = "Data"
    private static let issuer = "Data issuer"
    private static let format = Constants.claim169BiometricDataFormatKey
    private static let subformat = Constants.claim169BiometricDataSubFormatKey
    private static let fingerPositions = "Best Quality Fingers"
    private static let fingerPositionCodes = 0...10
    private static let vendorSubformatCodes = 100...200
    private static let enumNames: Set<String> = ["Gender", "Marital Status", "Binary Image Format"]
    private static let biometricNames = Set(Constants.claim169BiometricKeys)
    private static let identityKeys = Constants.claim169ReverseKeyMapper.first ?? [:]
    private static let biometricKeys = Constants.claim169ReverseKeyMapper.last ?? [:]
    private static let identityFields = indexFields(identityKeys)
    private static let biometricFields = indexFields(biometricKeys)
    private static let dataKey = Constants.claim169KeyMapper[data]!
    private static let dataUrlImageSubformats = [
        "image/png": "PNG",
        "image/jpeg": "JPEG",
        "image/jp2": "JPEG2000",
        "image/avif": "AVIF",
        "image/webp": "WEBP",
        "image/tiff": "TIFF",
    ]

    static func encode(_ identity: [String: Any]) throws -> [AnyHashable: Any] {
        try mapFields(identity, fields: identityFields) { field, value, path in
            if biometricNames.contains(field.name) { return try mapBiometrics(value, name: field.name) }
            if enumNames.contains(field.name) { return try requireEnum(value, fieldName: field.name, path: path) }
            if field.name == fingerPositions { return try mapFingerPositions(value, path: path) }
            return try requireText(value, path: path)
        }
    }

    // SwiftCBOR iterates dictionaries in an unspecified order. Sort encoded map keys at every depth.
    static func encodeDeterministically(_ item: CBOR) -> [UInt8] {
        switch item {
        case let .map(map):
            let entries = map.map { (key: encodeDeterministically($0.key), value: $0.value) }
                .sorted { $0.key.lexicographicallyPrecedes($1.key) }
            var result = containerHeader(.map, count: entries.count)
            for entry in entries {
                result.append(contentsOf: entry.key)
                result.append(contentsOf: encodeDeterministically(entry.value))
            }
            return result
        case let .array(items):
            return containerHeader(.array, count: items.count) + items.flatMap(encodeDeterministically)
        default:
            return item.encode()
        }
    }

    private static func containerHeader(_ container: Container, count: Int) -> [UInt8] {
        var header = CBOR.unsignedInt(UInt64(count)).encode()
        header[0] |= container.rawValue
        return header
    }

    private static func indexFields(_ keys: [String: String]) -> [String: Field] {
        var fields: [String: Field] = [:]
        for (key, name) in keys {
            guard let code = Int(key) else { continue }
            let field = Field(key: code, name: name)
            fields[key] = field
            fields[name.lowercased()] = field
        }
        return fields
    }

    private static func mapFields(
        _ input: [String: Any],
        fields: [String: Field],
        prefix: String = "",
        convert: (Field, Any, String) throws -> Any
    ) throws -> [AnyHashable: Any] {
        var mapped: [AnyHashable: Any] = [:]
        for (inputKey, value) in input {
            guard let field = fields[inputKey.lowercased()] else {
                mapped[inputKey] = value
                continue
            }
            let path = prefix + field.name
            guard mapped[field.key] == nil else {
                throw InvalidField(message: "Duplicate Claim 169 field: \(path)")
            }
            mapped[field.key] = try convert(field, value, path)
        }
        return mapped
    }

    private static func mapFingerPositions(_ value: Any, path: String) throws -> [Int] {
        guard let positions = value as? [Any] else {
            throw InvalidField(message: "\(path) must be an array of integers from 0 to 10")
        }
        return try positions.enumerated().map { index, value in
            let entryPath = "\(path)[\(index)]"
            let code = try requireInteger(value, path: entryPath)
            guard fingerPositionCodes.contains(code) else {
                throw InvalidField(message: "\(entryPath) must be an integer from 0 to 10")
            }
            return code
        }
    }

    private static func mapBiometrics(_ value: Any, name: String) throws -> Any {
        if name == face, let text = value as? String {
            // Certify templates supply faces as data URLs
            if text.hasPrefix("data:image/") {
                return [try mapBiometric(try dataUrlBiometric(text, path: "\(name)[0].\(data)"), path: "\(name)[0]")]
            }
            return [[dataKey: try requireBytes(text, path: "\(name)[0].\(data)")]]
        }

        if let entry = value as? [String: Any] {
            return [try mapBiometric(entry, path: "\(name)[0]")]
        }
        guard let entries = value as? [Any] else {
            throw InvalidField(message: "\(name) must be an array of biometric objects")
        }
        return try entries.enumerated().map { index, value in
            let path = "\(name)[\(index)]"
            guard let entry = value as? [String: Any] else {
                throw InvalidField(message: "\(path) must be a biometric object")
            }
            return try mapBiometric(entry, path: path)
        }
    }

    private static func dataUrlBiometric(_ dataUrl: String, path: String) throws -> [String: Any] {
        guard let comma = dataUrl.firstIndex(of: ","),
              dataUrl[..<comma].hasSuffix(";base64") else {
            throw InvalidField(message: "\(path) must be a Base64 data URL")
        }
        let mimeType = String(dataUrl[dataUrl.index(dataUrl.startIndex, offsetBy: 5)..<comma].dropLast(";base64".count))
        guard let subformatLabel = dataUrlImageSubformats[mimeType.lowercased()] else {
            throw InvalidField(message: "\(path) has an unsupported image type: \(mimeType)")
        }
        return [data: String(dataUrl[dataUrl.index(after: comma)...]), format: "Image", subformat: subformatLabel]
    }

    private static func mapBiometric(_ entry: [String: Any], path: String) throws -> [AnyHashable: Any] {
        var formatCode: Int?
        var subformatKey: Int?
        var biometric = try mapFields(entry, fields: biometricFields, prefix: path + ".") { field, value, fieldPath in
            switch field.name {
            case data: return try requireBytes(value, path: fieldPath)
            case issuer: return try requireText(value, path: fieldPath)
            case format:
                let code = try requireEnum(value, fieldName: format, path: fieldPath)
                formatCode = code
                return code
            case subformat:
                subformatKey = field.key
                return value
            default: return value
            }
        }

        guard biometric[dataKey] != nil else {
            throw InvalidField(message: "\(path).\(data) must contain biometric bytes")
        }
        if let subformatKey, let value = biometric[subformatKey] {
            let formatLabel = formatCode.flatMap { Constants.claim169BiometricFormatReverseValueMapper[$0] }
            biometric[subformatKey] = try requireSubformat(value, formatLabel: formatLabel, path: "\(path).\(subformat)")
        }
        return biometric
    }

    private static func requireSubformat(_ value: Any, formatLabel: String?, path: String) throws -> Int {
        let codes: [AnyHashable: Int]
        if let formatLabel {
            let labels = Constants.claim169BiometricSubFormatReverseValueMapper[formatLabel] ?? [:]
            codes = Dictionary(uniqueKeysWithValues: labels.compactMap { key, label in
                guard let code = key as? Int else { return nil }
                return (AnyHashable(label), code)
            })
        } else {
            codes = Constants.claim169ValueMapper[subformat] ?? [:]
        }

        let code = try readCode(value, codes: codes, path: path)
        let allowsVendorCodes = formatLabel == nil || formatLabel == "Image" || formatLabel == "Template"
        guard codes.values.contains(code) || (allowsVendorCodes && vendorSubformatCodes.contains(code)) else {
            throw InvalidField(message: "\(path) has an unsupported code for the selected data format")
        }
        return code
    }

    private static func requireEnum(_ value: Any, fieldName: String, path: String) throws -> Int {
        let codes = Constants.claim169ValueMapper[fieldName] ?? [:]
        let code = try readCode(value, codes: codes, path: path)
        guard codes.values.contains(code) else {
            throw InvalidField(message: "\(path) has an unsupported code: \(code)")
        }
        return code
    }

    private static func readCode(_ value: Any, codes: [AnyHashable: Int], path: String) throws -> Int {
        if let label = value as? String,
           let entry = codes.first(where: { ($0.key as? String)?.lowercased() == label.lowercased() }) {
            return entry.value
        }
        if let label = value as? String, Int32(label) == nil {
            throw InvalidField(message: "\(path) has an unsupported value: \(label)")
        }
        return try requireInteger(value, path: path)
    }

    private static func requireInteger(_ value: Any, path: String) throws -> Int {
        if let text = value as? String, let number = Int32(text) { return Int(number) }
        if let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
           let integer = Int32(exactly: number.doubleValue) { return Int(integer) }
        throw InvalidField(message: "\(path) must be an integer")
    }

    private static func requireText(_ value: Any, path: String) throws -> String {
        guard let text = value as? String else {
            throw InvalidField(message: "\(path) must be a text string")
        }
        return text
    }

    private static func requireBytes(_ value: Any, path: String) throws -> Data {
        if let bytes = value as? Data { return bytes }
        if let text = value as? String {
            // Hex digits are valid Base64 too, so hex input would silently decode to different bytes
            if !text.isEmpty, text.allSatisfy(\.isHexDigit) {
                throw InvalidField(message: "\(path) looks like hex; send it as Base64")
            }
            let padding = (4 - text.utf8.count % 4) % 4
            if let bytes = Data(base64Encoded: text + String(repeating: "=", count: padding)) {
                let canonical = bytes.base64EncodedString()
                if text == canonical || text == canonical.trimmingCharacters(in: CharacterSet(charactersIn: "=")) {
                    return bytes
                }
            }
        }
        throw InvalidField(message: "\(path) must be bytes or a valid Base64 string")
    }

    static func decode(_ item: CBOR) -> [String: Any] {
        guard case .map(let identity) = item else { return [:] }
        var mapped: [String: Any] = [:]
        for (key, value) in identity {
            let inputKey = String(describing: key.converToJsonCompatibleFormat())
            let name = identityKeys[inputKey] ?? inputKey
            if biometricNames.contains(name) {
                if case .array(let entries) = value {
                    mapped[name] = entries.map(decodeBiometric)
                } else {
                    mapped[name] = decodeBiometric(value)
                }
            } else {
                mapped[name] = value.converToJsonCompatibleFormat()
            }
        }
        return mapped
    }

    private static func decodeBiometric(_ item: CBOR) -> Any {
        guard case .map(let biometric) = item else { return item.converToJsonCompatibleFormat() }
        var mapped: [String: Any] = [:]
        for (key, value) in biometric {
            let inputKey = String(describing: key.converToJsonCompatibleFormat())
            let name = biometricKeys[inputKey] ?? inputKey
            if name == data, case .byteString(let bytes) = value {
                mapped[name] = Data(bytes).base64EncodedString()
            } else {
                mapped[name] = value.converToJsonCompatibleFormat()
            }
        }
        return mapped
    }

    static func remapJSON(_ identity: [String: Any]) -> [String: Any] {
        var mapped: [String: Any] = [:]
        for (key, value) in identity {
            let name = identityKeys[key] ?? key
            if biometricNames.contains(name) {
                mapped[name] = mapEntries(value, transform: remapBiometricJSON)
            } else {
                mapped[name] = value
            }
        }
        return mapped
    }

    private static func remapBiometricJSON(_ biometric: [String: Any]) -> [String: Any] {
        var mapped: [String: Any] = [:]
        for (key, value) in biometric {
            mapped[biometricKeys[key] ?? key] = value
        }
        return mapped
    }

    static func mapEntries(_ value: Any, transform: ([String: Any]) -> [String: Any]) -> Any {
        if let object = value as? [String: Any] { return transform(object) }
        if let array = value as? [Any] {
            return array.map { item -> Any in
                guard let object = item as? [String: Any] else { return item }
                return transform(object)
            }
        }
        return value
    }
}
