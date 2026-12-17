import Foundation

public func clearTemporaryDirectory() {
    let fileManager = FileManager.default
    let tempDirectory = fileManager.temporaryDirectory

    do {
        let tempFiles = try fileManager.contentsOfDirectory(at: tempDirectory, includingPropertiesForKeys: nil)
        for file in tempFiles {
            try fileManager.removeItem(at: file)
        }
    } catch {
        print("Error clearing temporary directory: \(error)")
    }
}

public func replaceValuesForClaim169(_ json: [String: Any]) -> [String: Any] {
    var result = json

    for (field, reverseMap) in Constants.claim169RootReverseValueMapper {
        if let rawValue = result[field],
           let normalized = normalize(rawValue),
           let mapped = reverseMap[normalized] {
            result[field] = mapped
        }
    }

    for biometricKey in Constants.claim169BiometricKeys {
        guard let value = result[biometricKey] else { continue }
        result[biometricKey] = Claim169Cbor.mapEntries(value, transform: replaceBiometricFormatCodes)
    }
    return result
}

private func replaceBiometricFormatCodes(_ entry: [String: Any]) -> [String: Any] {
    var biometric = entry
    let formatKey = Constants.claim169BiometricDataFormatKey
    let subformatKey = Constants.claim169BiometricDataSubFormatKey
    guard let formatValue = biometric[formatKey] else { return biometric }
    let formatLabel = (formatValue as? String)
        ?? normalize(formatValue).flatMap { Constants.claim169BiometricFormatReverseValueMapper[$0] }

    if let formatLabel {
        biometric[formatKey] = formatLabel
        if let subformatValue = biometric[subformatKey], let code = normalize(subformatValue),
           let label = Constants.claim169BiometricSubFormatReverseValueMapper[formatLabel]?[code] {
            biometric[subformatKey] = label
        }
    }
    return biometric
}

func replaceKeysAtDepth(
    json: Any,
    mapper: [String: String],
    targetDepth: Int,
    currentDepth: Int = 0
) -> Any {
    
    if let dict = json as? [String: Any] {
        var result: [String: Any] = [:]

        for (key, value) in dict {
            let newKey: String =
                (currentDepth == targetDepth) ? (mapper[key] ?? key) : key

            let processedValue: Any = replaceKeysAtDepth(
                json: value,
                mapper: mapper,
                targetDepth: targetDepth,
                currentDepth: currentDepth + 1
            )
            result[newKey] = processedValue
        }
        return result
    }

    
    if let array = json as? [Any] {
        return array.map {
            replaceKeysAtDepth(
                json: $0,
                mapper: mapper,
                targetDepth: targetDepth,
                currentDepth: currentDepth
            )
        }
    }

    
    return json
}


func normalize(_ value: Any) -> AnyHashable? {
    if let str = value as? String {
        return str.lowercased()
    }
    return value as? AnyHashable
}


