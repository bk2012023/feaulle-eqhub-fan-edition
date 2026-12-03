import Foundation

/// Feaulle's own published and gray-listed models from /products/simple-list?include_gray=true.
/// Some gray-listed products share a USB identifier and must not be distinguished by VID/PID alone.
struct FeaulleProduct: Identifiable, Hashable, Decodable, Sendable {
    let id: Int
    let title: String
    let displayName: String
    let productDescription: String?
    let shortName: String
    let productType: String
    let vendorID: Int
    let usbProductID: Int
    let isPublished: Bool
    let sourceImageURL: URL?
    let flatSourceID: String?
    private let resource: String?
    private let darkResource: String?
    private let flatBands: [FrequencyPoint]?

    private struct FrequencyPoint: Hashable, Decodable, Sendable {
        let frequency: Double
        let q: Double
    }

    var isHeadphone: Bool { productType == "headphone" }
    var decoderEditorURL: URL? {
        productType == "decoder" ? URL(string: "https://eqhub.feaulle.com/eq/decoder") : nil
    }
    var imageURL: URL? { resource.flatMap { StudioResource.url($0, "jpg") } }
    var darkHeroURL: URL? { darkResource.flatMap { StudioResource.url($0, "jpg") } }
    var bandCount: Int? { flatBands?.count }

    /// The Phantom has an official default work. Other verified models use the frequencies
    /// and Q values of a model-specific official peak-filter work with each gain set to zero.
    var flatSettings: EQSettings? {
        guard let flatBands, !flatBands.isEmpty else { return nil }
        return EQSettings(preamp: 0, bands: flatBands.map { EQBand(frequency: $0.frequency, q: $0.q) })
    }

    /// EQ Hub publishes works with device-specific prefixes such as “涟3-”.
    /// These differ from the product site's marketing names, e.g. “涟 LIAN III”.
    var tuningTitlePrefix: String {
        title.replacingOccurrences(of: #"^(?:Feaulle\s*|绯乐\s*)"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: "-", with: " ")
            .replacingOccurrences(of: #"([\p{Han}])([A-Za-z])"#, with: "$1 $2", options: .regularExpression)
            .components(separatedBy: " ").first ?? title
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, status, resource
        case displayName = "display_name"
        case productDescription = "product_description"
        case shortName = "short_name", productType = "product_type", vendorID = "vendor_id"
        case usbProductID = "device_product_id", sourceImageURL = "image_url"
        case flatSourceID = "flat_source_id", flatBands = "flat_bands"
        case darkResource = "dark_resource"
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        func usbID(_ key: CodingKeys) throws -> Int {
            let hex = try values.decode(String.self, forKey: key)
            guard hex.lowercased().hasPrefix("0x"), let number = UInt16(hex.dropFirst(2), radix: 16) else {
                throw DecodingError.dataCorruptedError(forKey: key, in: values, debugDescription: "Invalid USB identifier")
            }
            return Int(number)
        }
        id = try values.decode(Int.self, forKey: .id)
        title = try values.decode(String.self, forKey: .title)
        displayName = try values.decodeIfPresent(String.self, forKey: .displayName) ?? title
        productDescription = try values.decodeIfPresent(String.self, forKey: .productDescription)
        shortName = try values.decode(String.self, forKey: .shortName)
        productType = try values.decode(String.self, forKey: .productType)
        vendorID = try usbID(.vendorID)
        usbProductID = try usbID(.usbProductID)
        isPublished = try values.decode(String.self, forKey: .status) == "published"
        sourceImageURL = try values.decodeIfPresent(URL.self, forKey: .sourceImageURL)
        resource = try values.decodeIfPresent(String.self, forKey: .resource)
        darkResource = try values.decodeIfPresent(String.self, forKey: .darkResource)
        flatSourceID = try values.decodeIfPresent(String.self, forKey: .flatSourceID)
        flatBands = try values.decodeIfPresent([FrequencyPoint].self, forKey: .flatBands)
    }
}

enum ProductCatalog {
    static let all: [FeaulleProduct] = {
        guard let url = StudioResource.url("feaulle-products", "json"),
              let data = try? Data(contentsOf: url),
              let products = try? JSONDecoder().decode([FeaulleProduct].self, from: data) else { return [] }
        return products
    }()

    static let headphones = all.filter(\.isHeadphone).sorted {
        if $0.isPublished != $1.isPublished { return $0.isPublished }
        if ($0.id == 6) != ($1.id == 6) { return $0.id == 6 }
        return $0.id < $1.id
    }

    static func product(_ id: Int) -> FeaulleProduct? { all.first { $0.id == id } }
}
