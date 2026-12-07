import Foundation

struct TranslationTemplate:Codable {
    let source:String
    let target:String
}
struct LanguagePackage:Codable {
    let language,reviewStatus:String
    let strings:[String:String]
    let templates:[TranslationTemplate]?
}
final class TranslationCatalog:@unchecked Sendable {
    static let shared=TranslationCatalog(directory:Bundle.main.resourceURL!)
    private let packages:[String:LanguagePackage]
    private struct CompiledTemplate {
        let pattern:NSRegularExpression
        let target:String
        let parameters:Int
        let positions:[NSTextCheckingResult]
    }
    private let compiled:[String:[CompiledTemplate]]
    init(directory:URL) {
        var result:[String:LanguagePackage]=[:]
        for language in AppLanguage.allCases where language != .ru {
            if let data=try? Data(contentsOf:directory.appendingPathComponent("locale-"+language.rawValue+".json")),let package=try? JSONDecoder().decode(LanguagePackage.self,from:data),package.language==language.rawValue { result[language.rawValue]=package }
        }
        packages=result
        let parameter=try! NSRegularExpression(pattern:"⟦([0-9]+)⟧")
        compiled=result.mapValues { package in
            (package.templates ?? []).compactMap { template in
                let pieces=template.source.components(separatedBy:"⟦")
                guard pieces.count>1 else { return nil }
                var pattern="^"+NSRegularExpression.escapedPattern(for:pieces[0])
                for piece in pieces.dropFirst() {
                    guard let end=piece.firstIndex(of:"⟧") else { return nil }
                    pattern += "(.*?)"+NSRegularExpression.escapedPattern(for:String(piece[piece.index(after:end)...]))
                }
                guard let regex=try? NSRegularExpression(pattern:pattern+"$",options:.dotMatchesLineSeparators) else { return nil }
                let positions=parameter.matches(in:template.target,range:NSRange(template.target.startIndex...,in:template.target))
                return CompiledTemplate(pattern:regex,target:template.target,parameters:pieces.count-1,positions:positions)
            }
        }
    }
    func hasEntry(_ source:String,language:AppLanguage)->Bool { language == .ru || packages[language.rawValue]?.strings[source]?.isEmpty == false }
    func render(_ source:String,language:AppLanguage)->String {
        guard language != .ru,let package=packages[language.rawValue] else { return source }
        if let value=package.strings[source],!value.isEmpty { return value }
        for template in compiled[language.rawValue] ?? [] {
            guard let match=template.pattern.firstMatch(in:source,range:NSRange(source.startIndex...,in:source)),match.numberOfRanges==template.parameters+1 else { continue }
            let output=NSMutableString(string:template.target)
            for position in template.positions.reversed() {
                guard let indexRange=Range(position.range(at:1),in:template.target),let index=Int(template.target[indexRange]),index<template.parameters,let valueRange=Range(match.range(at:index+1),in:source) else { continue }
                output.replaceCharacters(in:position.range,with:String(source[valueRange]))
            }
            return output as String
        }
        return source
    }
}
func rwText(_ source:String)->String {
    let language=AppLanguage(rawValue:UserDefaults.standard.string(forKey:"roadwise.active.language") ?? AppLanguage.systemDefault.rawValue) ?? .ru
    return AppBrand.display(TranslationCatalog.shared.render(source,language:language))
}
