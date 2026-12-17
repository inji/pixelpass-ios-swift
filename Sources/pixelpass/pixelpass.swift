import Foundation
import base45_swift
import CoreImage
import Compression
import SwiftCBOR
import OSLog
import ZIPFoundation
#if canImport(UIKit)
import UIKit

extension Array where Element == UInt8 {
    func toHexString() -> String {
        return self.map { String(format: "%02x", $0) }.joined()
    }
}


public class PixelPass {
    public init()
    {
        
    }
    
    public func decodeBinary(data: [UInt8]) throws -> String? {
        clearTemporaryDirectory()
        
        let encodedData = Data(data)
        guard String(decoding: encodedData, as: UTF8.self).hasPrefix(Constants.zipHeader) else {
            throw decodeByteArrayError.UnknownBinaryFileTypeException
        }

        let tempZipFileURL = FileManager.default.temporaryDirectory.appendingPathComponent("temp.zip")
        try encodedData.write(to: tempZipFileURL)

        guard let archive = Archive(url: tempZipFileURL, accessMode: .read),
              let entry = archive[Constants.defaultZipFileName] else {
            os_log("Error accessing zip file or missing entry", log: OSLog.default, type: .error)
            return nil
        }

        var extractedData = Data()
        let _ = try archive.extract(entry) { extractedData.append($0) }

        return String(data: extractedData, encoding: .utf8)
    }

    public func decode(data: String) -> Data? {
        do {
            let base45DecodedData = try data.fromBase45()
            let compressionType: CompressionType =
                Zlib.isZlibStream(base45DecodedData) ? .zlib : .brotli
            let compressor = try CompressionFactory.create(type: compressionType)
            guard let decompressedData = compressor.decompress(base45DecodedData) else {
                os_log("Error decompressing data",log: OSLog.default,type: OSLogType.error)
                return nil
            }
            let byteArray = [UInt8](decompressedData)
            if let cborDecodedData = try? CBOR.decode(byteArray) {
                if let cborDecodedDataJsonDictionary = cborDecodedData.converToJsonCompatibleFormat() as? [String: Any], JSONSerialization.isValidJSONObject(cborDecodedDataJsonDictionary) {
                    let jsonData = try JSONSerialization.data(
                        withJSONObject: cborDecodedDataJsonDictionary,
                        options: [.withoutEscapingSlashes]
                    )
                    return jsonData
                } else {
                    os_log("Decoded CBOR data is not a valid JSON object",log: OSLog.default,type: OSLogType.error)
                    return decompressedData                }
            } else {
                return decompressedData
            }
        } catch {
            os_log("Error during Base45 decoding, decompression, or CBOR decoding",log: OSLog.default,type: OSLogType.error)
            return nil
        }
    }
    
    public func generateQRData(_ input: String, compressionType: CompressionType = .zlib) -> String? {
        do {
            var compressedData: Data
            let compressor = try CompressionFactory.create(type: compressionType)
            var base45EncodedString = ""
            guard !input.isEmpty else {
                return nil
            }

            if let jsonDataToVerify = input.data(using: .utf8), let jsonData = try? JSONSerialization.jsonObject(with: jsonDataToVerify) {
                let cborEncodableData = convertToCBOREncodableFormat(input: jsonData)
                let cborEncodedData = cborEncodableData.encode()

                guard let compressed = compressor.compress(data: cborEncodedData) else {
                    os_log("Error compressing data", log: OSLog.default, type: OSLogType.error)
                    return nil
                }

                compressedData = compressed
            } else {
                os_log("Data is not a valid JSON", log: OSLog.default, type: OSLogType.error)

                guard let compressed = compressor.compress(data: input) else {
                    os_log("Error compressing data", log: OSLog.default, type: OSLogType.error)
                    return nil
                }

                compressedData = compressed
            }
            base45EncodedString = compressedData.toBase45()
            return base45EncodedString
        } catch {
            os_log(
                "Unsupported compression type",
                log: OSLog.default,
                type: .error
            )
            return nil
        }
    }
    public func generateQRImageData(
        qrText: String,
        ecc: ECC = .L
    ) -> Data? {

        guard let data = qrText.data(using: String.Encoding.ascii) else {
           return nil
        }


        if let filter = CIFilter(name: "CIQRCodeGenerator") {
            filter.setValue(data, forKey: "inputMessage")
            filter.setValue(ecc.rawValue, forKey: "inputCorrectionLevel")

            if let qrImage = filter.outputImage {
                let context = CIContext(options: nil)
                if let cgImage = context.createCGImage(qrImage, from: qrImage.extent) {
                    let uiImage = UIImage(cgImage: cgImage)
                    return uiImage.pngData()
                }
            }
        }

        return nil
    }

    
    public func generateQRCode(data: String, ecc: ECC = ECC.L, header: String = "", compressionType: CompressionType = .zlib) -> Data? {
        guard let qrText = generateQRData(data, compressionType: compressionType) else {
                return nil
            }

            return generateQRImageData(
                qrText: qrText + header,
                ecc: ecc
            )
    }
    
    public func getMappedData(stringData: String, mapper: [String:String], cborEnable : Bool = false) -> String {
        let jsonData = stringData.data(using: .utf8)!
        let mappedJSON = translateToJSON(jsonData: jsonData, mapper: mapper)
        do {
            if !cborEnable{
                let decoded =  try JSONSerialization.data(withJSONObject: mappedJSON, options: [])
                if let str = String(data: decoded, encoding: .utf8) {
                    return str
                }
            }
        }catch {
            os_log("Error: %{PUBLIC}@", log: OSLog.default, type: .error, error.localizedDescription)
            return ""
        }
        
        let cborEncodableData = convertToCBOREncodableFormat(input: mappedJSON)
        return cborEncodableData.encode().toHexString()
    }
    
    /// Returns "" for invalid Claim 169 input; use `encodeClaim169(jsonData:)` to get the error.
    public func getMappedData(
            jsonData: [String: Any],
            keyMapper: [String: Any] = Constants.claim169KeyMapper,
            valueMapper: [String: [AnyHashable: Any]] = Constants.claim169ValueMapper,
            cborEnable: Bool = false
        ) -> Any {

            let usesClaim169 = (keyMapper as NSDictionary).isEqual(to: Constants.claim169KeyMapper)
                && (valueMapper as NSDictionary).isEqual(to: Constants.claim169ValueMapper)
            if cborEnable && usesClaim169 {
                do {
                    return try encodeClaim169(jsonData: jsonData)
                } catch {
                    os_log("Invalid Claim 169 input: %{PUBLIC}@", log: .default, type: .error, error.localizedDescription)
                    return ""
                }
            }

            let mapped = mapJsonWithKeyAndValueMapper(
                jsonData,
                keyMapper: keyMapper,
                valueMapper: valueMapper
            )

            if cborEnable {
                let cbor = convertToCBOREncodableFormat(input: mapped)
                return cbor.encode().toHexString()
            }

            return mapped
        }
    
    /// Encodes Claim 169 fields as CBOR hex and reports invalid field values.
    public func encodeClaim169(jsonData: [String: Any]) throws -> String {
        let mapped = try Claim169Cbor.encode(jsonData)
        guard let cbor = convertToCBOREncodableFormat(input: mapped) else {
            throw Claim169Cbor.InvalidField(message: "Unable to encode Claim 169 data")
        }
        return Claim169Cbor.encodeDeterministically(cbor).toHexString()
    }

    public func getMappedData(
        jsonArray: [[String: Any]],
        keyMapper: [String: Any] = Constants.claim169KeyMapper,
        valueMapper: [String: [AnyHashable: Any]] = Constants.claim169ValueMapper,
        cborEnable: Bool = false
    ) -> [Any] {

        return jsonArray.map {
            getMappedData(
                jsonData: $0,
                keyMapper: keyMapper,
                valueMapper: valueMapper,
                cborEnable: cborEnable
            )
        }
    }
    
    

    
    public func decodeMappedData(stringData: String, mapper: [String: String]) -> [String: String]? {
        do {
            let data = [UInt8](Data(hexString: stringData) ?? Data())
            if !data.isEmpty {
                let cborDecodedData = try? CBOR.decode(data)
                let cborDecodedDataJsonDictionary = cborDecodedData?.converToJsonCompatibleFormat()
                
                let jsonData = try JSONSerialization.data(
                    withJSONObject: cborDecodedDataJsonDictionary!,
                    options: [.withoutEscapingSlashes]
                )
                return translateToJSON(jsonData: jsonData, mapper: mapper)
            }
            else{
                let jsonData = stringData.data(using: .utf8)!
                return translateToJSON(jsonData: jsonData, mapper: mapper)
            }
        } catch {
            os_log("Error: %{PUBLIC}@", log: OSLog.default, type: .error, error.localizedDescription)
            return nil
        }
    }
    
    public func decodeMappedData(
        data: String,
        keyMapper: [[String: String]] = Constants.claim169ReverseKeyMapper,
        valueMapper: ([String: Any]) -> [String: Any] = replaceValuesForClaim169
    ) -> String {

        let usesClaim169 = keyMapper == Constants.claim169ReverseKeyMapper
        let json: [String: Any]
        if let bytes = Data(hexString: data), let cbor = try? CBOR.decode([UInt8](bytes)) {
            json = usesClaim169 ? Claim169Cbor.decode(cbor) : (cbor.converToJsonCompatibleFormat() as? [String: Any] ?? [:])
        } else {
            let parsed = (try? JSONSerialization.jsonObject(with: Data(data.utf8))) as? [String: Any] ?? [:]
            json = usesClaim169 ? Claim169Cbor.remapJSON(parsed) : parsed
        }

        let remapped: [String: Any]
        if usesClaim169 {
            remapped = json
        } else {
            let mapped = keyMapper.enumerated().reduce(json as Any) { claims, pair in
                replaceKeysAtDepth(json: claims, mapper: pair.element, targetDepth: pair.offset)
            }
            guard let mapped = mapped as? [String: Any] else { return "" }
            remapped = mapped
        }

        let final = valueMapper(remapped)

        let encoded = try? JSONSerialization.data(withJSONObject: final, options: [])
        return encoded.flatMap { String(data: $0, encoding: .utf8) } ?? ""
    }

    
    func translateToJSON(jsonData: Data, mapper: [String: String]) -> [String: String] {
        do {
            guard let jsonObject = try JSONSerialization.jsonObject(with: jsonData, options: []) as? [String: Any] else {
                return [:]
            }
            var result = [String: String]()
            for (key, value) in jsonObject {
                let mappedKey = mapper[key] ?? key
                result[mappedKey] = value as? String
            }
            return result
        } catch {
            print("Error decoding JSON data: \(error)")
            return [:]
        }
    }
    public func toJson(base64UrlEncodedCborEncodedString:String) throws -> Any {
        do{
            guard let decodedBase64Data = Data(base64EncodedURLSafe: base64UrlEncodedCborEncodedString) else {
                os_log("Invalid base64 URL string provided",log: OSLog.default, type: .error)
                throw decodeByteArrayError.customError(description: "Error while base64 url decoding the data")
            }
            
            let inputToCBORDecode = Array(decodedBase64Data)
            if let cborDecodedData = try? CBOR.decode(inputToCBORDecode) {
                if let cborInJSON = cborDecodedData.converToJsonCompatibleFormat() as? [String: Any], JSONSerialization.isValidJSONObject(cborInJSON) {
                    return cborInJSON
                } else {
                    os_log("Decoded CBOR data is not a valid JSON object",log: .default,type: .error)
                    throw decodeError.customError(description: "CBOR data is not a valid JSON object")            }
            } else {
                os_log("Error while CBOR decoding the data",log: .default,type: .error)
                throw decodeError.customError(description: "CBOR decoding failed")
            }
        }
        catch let error {
            os_log("error occurred while parsing  data - %{PUBLIC}@",log: .default, type: .error, error.localizedDescription)
            throw decodeByteArrayError.customError(description: "error occurred while parsing  data - \(error.localizedDescription)")
        }
    }
    
    public func decodeMappedData(
        dataArray: [String],
        keyMapper: [[String: String]] = Constants.claim169ReverseKeyMapper,
        valueMapper: ([String: Any]) -> [String: Any] = replaceValuesForClaim169
    ) -> [String] {
        return dataArray.map { item in
            decodeMappedData(
                data: item,
                keyMapper: keyMapper,
                valueMapper: valueMapper
            )
        }
    }
}
#endif

