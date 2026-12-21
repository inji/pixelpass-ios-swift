
# PixelPass

PixelPass is a Swift library designed for encoding, decoding, and generating QR codes. It leverages Base45 encoding and supports both Zlib and Brotli compression to manage data efficiently, making it particularly useful for mobile applications where data size and integrity are crucial.

## Features

- **Base45 Encoding/Decoding**: Encode and decode strings using Base45.
- **Zlib & Brotli Compression/Decompression**: Supports both Zlib and Brotli compression for encoding and automatic decompression during decoding.
- **QR Code Generation**: Create QR codes from strings with customizable error correction levels.
- Convert CBOR encoded base64Url string to JSON
- Brotli compression/decompression is available on iOS 15 and above. The package still supports iOS 13 and 14, but there Brotli is not supported: `generateQRData` with `.brotli` and `decode` of a Brotli QR code both return `nil`, including QR codes issued by Kotlin, JS or Inji Certify. Zlib works on every supported version.
- Brotli encoding uses Apple's Compression framework, which only offers Brotli level 2. For small payloads such as QR data this is usually larger than Zlib, so prefer the default `.zlib` when encoding on iOS. Decoding reads Brotli from any platform at any level.

## Installation

To include PixelPass in your Swift project:
- Clone the PixelPass library locally.
- Create a new Swift project.
- Add package dependency: PixelPass


## API Reference

### `generateQRCode(data: String, ecc: ECC = .L, header: String = "", compressionType: CompressionType = .zlib)`

Generates a QR code from the provided string. The input is encoded internally,
an optional header is appended as a suffix, and the resulting QR code is returned
as PNG data.


**Parameters:**
- `data`: The string to encode and generate a QR code from.
- `ecc`: Error correction level with a default of `.L`.
- `header`: A string prepended to the encoded data, optional.
- `compressionType`: Compression algorithm to use. Defaults to `.zlib`. Use `.brotli` to generate a Brotli-compressed QR code.

**Returns:**
- Data representing the QR code image in PNG format, or `nil` if an error occurs.

**Example Usage:**

```swift
let pixelPass = PixelPass()
if let qrCodeData = pixelPass.generateQRCode(data: "Hello, World!", ecc: .M, header: "HDR") {
    // Use qrCodeData in your application (e.g., display in an ImageView)
}
```
### `generateQRData(input: String, compressionType: CompressionType = .zlib) -> String?`

Generates a Base45 encoded string from the provided input after compressing it using the selected compression algorithm. Zlib is used by default, and Brotli can be selected explicitly. This method handles the compression and encoding of the input string.

**Parameters:**
- `input`: The string to compress and encode.
- `compressionType`: Compression algorithm to use. Defaults to `.zlib`. Use `.brotli` to generate Brotli-compressed payloads.

**Returns:**
- The Base45 encoded string, or `nil` if an error occurs.

**Example Usage:**

```swift
let pixelPass = PixelPass()

// Default (Zlib)
if let zlibData = pixelPass.generateQRData("Hello, World!") {
    print(zlibData)
}

// Brotli
if let brotliData = pixelPass.generateQRData(
    "Hello, World!",
    compressionType: .brotli
) {
    print(brotliData)
}
```

### `decode(data: String) -> Data?`

Decodes a Base45 encoded string compressed using either Zlib or Brotli. The compression format is detected automatically during decoding. On iOS 13 and 14, Brotli data returns `nil`. This method handles the decompression and Base45 decoding of the input string.

**Parameters:**
- `data`: The Base45 encoded compressed string.

**Returns:**
- The decompressed and decoded data as a `Data` object, or `nil` if an error occurs.

**Example Usage:**

```swift
let pixelPass = PixelPass()
if let decodedData = pixelPass.decode("EncodedStringHere") {
    print(String(data: decodedData, encoding: .utf8) ?? "Failed to decode.")
}
```

### `decode(data: [UInt8]) -> String?`

- `data` - The ByteArray of the zip file.

```swift
let pixelPass = PixelPass()
if let decodedData = pixelPass.decode(<[UInt8]-of-zip>) {
    print(String(data: decodedData, encoding: .utf8))
}
```
The `decode` will take a `UInt8ByteArray`  as parameter and gives us unzipped string. Currently only zip binary data is only supported.

### `getMappedCborData(jsonData: [String:String], mapper: [String:String]) -> [UInt8]`

Maps the given JSON data with mapper provided and encodeds to CBOR.

**Parameters:**
- `jsonData`: The JSON data to be mapped with mapper and encoded to CBOR.
- `mapper`: The MAP of replacement keys for JSON to re-map the given JSON keys.
- `cborEnable`: The flag to enable CBOR encoding. Defaults to false.

**Returns:**
- The CBOR encoded HEX array as a `[UInt8]` object if cborEnable set to be true. Else returns just the re-maped JSON string.

**Example Usage:**

```swift
let pixelPass = PixelPass()
let jsonData = ["id": "207"]
let mapper = ["id": "1"]
let cborEncodedData = pixelPass.getMappedCborData(jsonData: jsonData,mapper: mapper).toHexString()
print(String(data: cborEncodedData, encoding: .utf8))
```


### `decodeMappedCborData(cborEncodedString: String, mapper: [String: String]) -> [String: String]?`

Decodes the given string data from CBOR if its CBOR encoded and re-maps with mapper provided.

**Parameters:**
- `cborEncodedString`: The CBOR endoded string data to be decoded.
- `mapper`: The MAP of replacement keys for JSON to re-map the given JSON keys.

**Returns:**
- The JSON data as a `[String: String]?` object, or `nil` if an error occurs.

**Example Usage:**

```swift
let pixelPass = PixelPass()
let mapper = ["1": "id", "2": "name", "3": "l_name"]
let data = "a302644a686f6e01633230370365486f6e6179"
if let decodedData = pixelPass.decodeMappedCborData(cborEncodedString: data, mapper: mapper) {
    print(String(data: decodedData, encoding: .utf8) ?? "Failed to decode.")
}
```

### Claim 169 CBOR mapping

Use `encodeClaim169(jsonData:)` to encode standard Claim 169 fields as CBOR hex. It throws an error with the field path if a value is invalid. With the default mappers and CBOR enabled, the existing `getMappedData` overload uses the same rules and returns an empty string if validation fails.

Pass biometric `Data` as Swift `Data` or standard Base64; text made only of hex digits is rejected, because it would otherwise decode as Base64 into different bytes. Structured biometrics are encoded as arrays of maps with byte strings. A `data:image/…;base64,…` URL supplied as `Face` becomes a one-element image entry, with the sub format taken from the image type (PNG, JPEG, JPEG 2000, AVIF, WEBP or TIFF); other image types are rejected. Legacy binary image fields are retained. `decodeMappedData(data:)` returns biometric byte strings as padded Base64 and resolves known format codes to labels. It also accepts legacy single biometric objects and text values.

###  `toJson(base64UrlEncodedCborEncodedString)`

converts the provided encoded CBOR in base64 encoded format to JSON format

**Parameters:**
- `base64UrlEncodedCborEncodedString` - base64url-encoded representation of the CBOR-encoded data

**Returns:**
- decoded data in JSON format

**Example Usage:**

```swift
let pixelPass = PixelPass()
do {
    let data = "omd2ZXJzaW9uYzEuMGRkYXRhgaJiazFidjFiazKiZGsyLjGhZmsyLjEuMYHYGEmhZmsyLjEuMQFkazIuMoRDoQEmoRghWQFjMIIBXzCCAQSgAwIBAgIGAYwpA4_aMAoGCCqGSM49BAMCMDYxNDAyBgNVBAMMKzNfd1F3Y3Qxd28xQzBST3FfWXRqSTRHdTBqVXRiVTJCQXZteEltQzVqS3MwHhcNMjMxMjAyMDUzMjI4WhcNMjQwOTI3MDUzMjI4WjA2MTQwMgYDVQQDDCszX3dRd2N0MXdvMUMwUk9xX1l0akk0R3UwalV0YlUyQkF2bXhJbUM1aktzMFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAEQw7367PjIwU17ckX_G4ZqLW2EjPG0efV0cYzhvq2Ujkymrc33RVkgEE6q9iAAeLhl85IraAzT39SjOBV1EKu3jAKBggqhkjOPQQDAgNJADBGAiEAo4TsuxDl5-3eEp6SHDrBVn1rqOkGGLoOukJhelndGqICIQCpocrjWDwrWexoQZOOrwnEYRBmmfhaPor2OZCrbP3U69gYWLulZmsyLjIuMWMxLjBmazIuMi4yZnYyLjIuMmZrMi4yLjOhdmNvbS5leGFtcGxlLm5hbWVzcGFjZTGhAVggChSiDWMcNBzAxM6I-CuUe0P15BIwt06OIiNYkNyITxRmazIuMi40ZnYyLjIuNGZrMi4yLjWjYWHAdDIwMjMtMTItMDRUMTI6NDk6NDFaYWLAdDIwMjMtMTItMDRUMTI6NDk6NDFaYWPAdDIwMzMtMTItMDRUMTI6NDk6NDFaWEAE6jL7xUnhRbxd1LNq9xBA8G_RXGqFhc1GlKASbsfu7Mk-UJZzPvHis7zMRfYl2GNNgiTN-zbjFX_5IDdLi0jr"
    let decodedData = try pixelPass.toJson(base64UrlEncodedCborEncodedString: data)

    print(decodedData)
} catch {
    print("error occurred while decoding \(error.localizedDescription)")
}
```


### `generateQRImageData(qrText: String, ecc: ECC = .L) -> Data?`

Generate a QR code from a full QR string and returns **PNG image data**.

**Parameters:**
- `qrText`: The fully encoded QR string (e.g., from `generateQRData` + optional header).
- `ecc`: Error correction level with a default of `.L`.

**Returns:**
- A `Data` object containing PNG image bytes of the QR code, or `nil` on failure.

**Example Usage:**

```swift
let pixelPass = PixelPass()

// First generate the QR string
if let qrString = pixelPass.generateQRData("Hello World") {
    // Then render the image data
    if let imageData = pixelPass.generateQRImageData(qrText: qrString, ecc: .M) {
        // Now you can create a UIImage
        let uiImage = UIImage(data: imageData)
        // Use it in your UI
    }
}
```
