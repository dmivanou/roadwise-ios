import Foundation
import CryptoKit

/// Case-owned, after-answer object memos; never reuse a changed base question's scene.
/// The prompt allowlist was inspected for the 2026-10-15 course revision. Unknown or
/// changed conditions fall back to text until reviewed. These are not road reconstructions.
struct UnderstandingVisual {
    let caseID, fingerprint, country: String
    let diagram: LearningDiagram

    func matches(_ item: UnderstandingCase, country: String) -> Bool {
        self.country == country && caseID == item.id && fingerprint == item.fingerprint &&
        diagram.condition == item.prompt && diagram.valid && !diagram.beforeAnswer
    }
    func visible(for item: UnderstandingCase, country: String, checked: Bool) -> Bool {
        matches(item, country: country) && (item.role == "worked" || checked)
    }
    static func make(for item: UnderstandingCase, country: String) -> Self? {
        guard LearningPreferences.countries.contains(country),
              item.id.hasPrefix(country.lowercased() + "-understanding-"), item.scene == nil,
              let profile = profiles[item.id],
              SHA256.hash(data: Data(item.prompt.utf8)).map({ String(format: "%02x", $0) }).joined() == profile.promptSHA256,
              item.prompt.contains(profile.evidence) else { return nil }
        let diagram = LearningDiagram(britishFeature: nil, subject: profile.subject,
            variant: profile.variant, signal: nil, lineStyle: nil, lineColor: nil,
            gateState: nil, beaconColor: nil, laneCount: nil, towType: nil,
            cycleType: nil, transportType: profile.transportType, lampSide: profile.lampSide,
            regulatorFacing: nil, regulatorArms: nil, evidence: [profile.evidence],
            condition: item.prompt, beforeAnswer: false, metrics: [], scale: "symbolic-not-to-scale")
        guard diagram.valid else { return nil }
        return .init(caseID: item.id, fingerprint: item.fingerprint, country: country, diagram: diagram)
    }
    private struct Profile: Decodable {
        let id, promptSHA256, evidence: String
        let subject: LearningDiagram.Subject
        let variant: LearningDiagram.Sign?
        let transportType: LearningDiagram.TransportType?
        let lampSide: LearningDiagram.LampSide?
    }
    private static let profiles: [String: Profile] = {
        guard let entries = try? JSONDecoder().decode([Profile].self, from: Data(profileJSON.utf8)),
              Set(entries.map(\.id)).count == entries.count else { return [:] }
        return Dictionary(uniqueKeysWithValues: entries.map { ($0.id, $0) })
    }()
    private static let profileJSON = #"""
[
  {"id":"by-understanding-009","promptSHA256":"a6104be0f6954635c06c341ffc37b1a3808bc1379ed99dc21225ff703e5bdff8","subject":"pedestrian","evidence":"Пешеход"},
  {"id":"by-understanding-010","promptSHA256":"089636f020017eeabc4e54ceab72083e2d33cd375dd3383b8c435fd5e5dd3d5c","subject":"pedestrian","evidence":"Пешеход"},
  {"id":"by-understanding-011","promptSHA256":"85ea6d52e4e59008785c1574f76f0724e9f8b6de5796b310711461b9d8d0cbbf","subject":"pedestrian","evidence":"пешеход"},
  {"id":"by-understanding-013","promptSHA256":"3b4494fc92e3f26be492ebe9bccd8a7983b5f63e5f6c6d3a5a62321d3be5f727","subject":"parking","evidence":"остановиться"},
  {"id":"by-understanding-014","promptSHA256":"1b5037854b7fe5b8218f5e08eaa93758021b22d69925ad1d7fa73bbc7bd0cd57","subject":"parking","evidence":"остановиться"},
  {"id":"by-understanding-015","promptSHA256":"9f605ac32cf68337e4a5d91ae3fbbb1f96ee3b3d9087fbc6185200035bf6e7e0","subject":"parking","evidence":"остановиться"},
  {"id":"by-understanding-016","promptSHA256":"ca3aa2a23f65a507e83e27d70c6f62a068e99b775cead21ada64e426495930ae","subject":"parking","evidence":"остановиться"},
  {"id":"by-understanding-017","promptSHA256":"f9520629fa5a480d8553d803d226e41ed1c0f128294b980b02297ff39dcac35d","subject":"headlights","evidence":"дальним","lampSide":"front"},
  {"id":"by-understanding-018","promptSHA256":"780d764da97cd516ae5ab6fdd6c78e94df6c517c4b0f5d9cb576abb1d43ca9f2","subject":"headlights","evidence":"дальним","lampSide":"front"},
  {"id":"by-understanding-019","promptSHA256":"3ae797648028c313f6808d5d7f4771be219a487816e7696dfd93de8defed805e","subject":"headlights","evidence":"дальний","lampSide":"front"},
  {"id":"by-understanding-020","promptSHA256":"8ebaeb40feab1840f74d2fabc6e19be3ae5b1dff3a2cbf5fe1e42b21bfa20423","subject":"headlights","evidence":"фары","lampSide":"front"},
  {"id":"by-understanding-021","promptSHA256":"99bb167227f7ab29b9fc8fd0900dba3f9bed5984a3b252d274a7e65d09079f7e","subject":"sign","evidence":"STOP","variant":"stop"},
  {"id":"by-understanding-022","promptSHA256":"108da40fe7008a905cd8c36beaab785fc53de30a9150ac645efadc202c10f6b6","subject":"sign","evidence":"STOP","variant":"stop"},
  {"id":"by-understanding-023","promptSHA256":"3921f9fc42671d72d94045364a3673f0a5799f85cb8de6ba360b2ca904364650","subject":"sign","evidence":"Уступить дорогу","variant":"yield"},
  {"id":"by-understanding-024","promptSHA256":"d2d744cc7367588e09bdc6712fd3ec651c27b5d9c88b95d0ba97e00a11a66e9e","subject":"sign","evidence":"Уступить дорогу","variant":"yield"},
  {"id":"de-understanding-017","promptSHA256":"e2a8e35eb0ef64417dd5aa2803e890b00efb31d3e6e5843f1ac98c3f6cce2506","subject":"pedestrian","evidence":"Пешеход"},
  {"id":"de-understanding-018","promptSHA256":"9fe5c67dfdc59be5f16de206b8052517da4538d2cf112e38d469ac252a4576cf","subject":"pedestrian","evidence":"Человек"},
  {"id":"de-understanding-019","promptSHA256":"7fa69b25830376cf7987e2ba0951d6dc61003c8d1e9ffb6fbb082634639be875","subject":"pedestrian","evidence":"человек"},
  {"id":"de-understanding-021","promptSHA256":"b34812e3afd2b57c76b2ffa11c6082dba2c37fbac9c935b9d0289a31653c69e0","subject":"bicycle","evidence":"Велосипедист"},
  {"id":"de-understanding-022","promptSHA256":"5fb8ca0e4b754aa6a85bcc94436d9554718c822b4769b132cd42be24e0d058f5","subject":"bicycle","evidence":"велосипедист"},
  {"id":"de-understanding-023","promptSHA256":"d10583754793d391115d2eda932249acf70c1b5d22f9efaf281c5dffab8dbe47","subject":"bicycle","evidence":"велосипедист"},
  {"id":"de-understanding-024","promptSHA256":"5043a9b89fa9e893e4c82b167ab00d24dfa8f7b2808f13d044a38dad6d94d2d7","subject":"bicycle","evidence":"Велосипедист"},
  {"id":"de-understanding-025","promptSHA256":"18deacfa6bfdbd316e13ffb5e69d8bf1725cbfb5cbf6c4b352e49bc1fbe14337","subject":"speed","evidence":"км/ч"},
  {"id":"de-understanding-026","promptSHA256":"8133c58fa6215047daac695061e485c2de96bc6dcc2779437568b838be43beb2","subject":"speed","evidence":"км/ч"},
  {"id":"de-understanding-027","promptSHA256":"2ec942c0ac88be8191fed7b8c2cecd6be5aab294aed78c371952d0fc2610e173","subject":"speed","evidence":"км/ч"},
  {"id":"de-understanding-028","promptSHA256":"f203f4170ba7918e2cae08ff0f6e3cff381ba6ba5d188bfe8086cd23992aab39","subject":"speed","evidence":"км/ч"},
  {"id":"de-understanding-029","promptSHA256":"1b0dfe3bce2715947da22af34ce4c2099a7926d2a974c52d98b776400ebda3a0","subject":"speed","evidence":"максимум"},
  {"id":"de-understanding-030","promptSHA256":"29be9d7d85b36e1ee47418c1d021929e197992550d2e730010c24a9bcd87b9ea","subject":"speed","evidence":"максимум"},
  {"id":"de-understanding-031","promptSHA256":"b1d2de9799e97f677537be7a3da6e25874af4bd18c8d69280b68ab7d9fde703b","subject":"speed","evidence":"максимум"},
  {"id":"de-understanding-032","promptSHA256":"9419511e93283c72ebc46dab67679c591eed6d8633e0f4bc7eec41eba9095ae6","subject":"speed","evidence":"максимум"},
  {"id":"de-understanding-033","promptSHA256":"f44b68b420f93b01005af625eb99a82544a9296ad5bf6d9c6fe4b10327d2b438","subject":"parking","evidence":"останов"},
  {"id":"de-understanding-034","promptSHA256":"9307d4d24a0ce7b02a53c2d5913abbdf20ecbb70d021d728208071dfaae8a909","subject":"parking","evidence":"ждёшь"},
  {"id":"de-understanding-035","promptSHA256":"48a4ff6aebb71f85aa7aa7d2f91f89d10cb9fa39de69c00bb03a9960b11dd1f9","subject":"parking","evidence":"останов"},
  {"id":"de-understanding-036","promptSHA256":"66e893b1c027fe91e2448ad90cb2d9dc3e06cf6afe743343299078f62c83030b","subject":"parking","evidence":"останов"},
  {"id":"de-understanding-037","promptSHA256":"1213887089f052e7a4b5b37903d9a58ee2e61ebb9560bf28cef7cbe3d83ab4b4","subject":"parking","evidence":"парков"},
  {"id":"de-understanding-038","promptSHA256":"065d07bdb88c97ef9f67fde1b89fcb69837e6fb4f8433cedd6230d4de0690cb3","subject":"parking","evidence":"парков"},
  {"id":"de-understanding-039","promptSHA256":"2a111eeb7fe252ef7b7db0743ffec7870dc372acbd550b264a9b32742dcc71bc","subject":"parking","evidence":"парков"},
  {"id":"de-understanding-041","promptSHA256":"0aab86d816e4226827883d07896c9df51d2b607ab18d0011223d2da4e7fb0911","subject":"speed","evidence":"км/ч"},
  {"id":"de-understanding-042","promptSHA256":"e8811990b75c2faaf854137f2a22098e4983eb69cbfe96c1e62d60d04a5e0098","subject":"speed","evidence":"км/ч"},
  {"id":"de-understanding-043","promptSHA256":"5e8b216b0d7d96face927108aa790653f324988d58878f87b7a050d2417243ef","subject":"speed","evidence":"км/ч"},
  {"id":"de-understanding-044","promptSHA256":"b600fa4e691d9371c2597beed930e205c942a3b7aecfa878ae6680e8293e6337","subject":"speed","evidence":"км/ч"},
  {"id":"de-understanding-045","promptSHA256":"d266a01f157e64846635460dc8e41cd0e48691c16cd148c1146b48702aae9a83","subject":"attention","evidence":"видно"},
  {"id":"de-understanding-046","promptSHA256":"f41b3e5f4eba8ef879acdc19e24661f8cb09601afeabe3058fdcb088fffbaa26","subject":"attention","evidence":"Видно"},
  {"id":"de-understanding-047","promptSHA256":"4a9a6e2f852011385a11d0a09321083976609dada34551a6d3d20c61580c8847","subject":"attention","evidence":"видно"},
  {"id":"de-understanding-048","promptSHA256":"1153808aca5b608783ae2e92a442fc9684755bd0faca82a45839e23f28a93380","subject":"attention","evidence":"видно"},
  {"id":"gb-understanding-001","promptSHA256":"b7666fc9056c4675261c4c35dc4149acbd880e55dff2aa09359be7bba7dcdc32","subject":"pedestrian","evidence":"Пешеход"},
  {"id":"gb-understanding-002","promptSHA256":"45bc989673f3651b697efb19e8b6ff8b6e553eaf23429c88e0df3a132553db5d","subject":"pedestrian","evidence":"Пешеход"},
  {"id":"gb-understanding-004","promptSHA256":"11e77450671024ce68208e801ad49f461ee37c049fef0af5e5d3b1ac74a57ad8","subject":"attention","evidence":"проверки"},
  {"id":"gb-understanding-005","promptSHA256":"2ccb349785ba7e9ec6dc84ffd1f7d2e46a9425b5f74416dd2d5fc5d8d26f4c83","subject":"pedestrian","evidence":"взрослый"},
  {"id":"gb-understanding-006","promptSHA256":"4613b1c7a2e3c1a1c4f1ccbcdee8e5d20a554a132c61a2fe03f2b302f507b60b","subject":"pedestrian","evidence":"человек"},
  {"id":"gb-understanding-007","promptSHA256":"28582c11734ca3160ddb84657926be7b5fd9fdeef3a1077bee214e13a42068ea","subject":"pedestrian","evidence":"Пешеход"},
  {"id":"gb-understanding-008","promptSHA256":"49f9eb1b44717f3dd8f79e8f8d278aec94ca115aae87197bc64564f02b0e212b","subject":"bicycle","evidence":"Велосипедист"},
  {"id":"gb-understanding-013","promptSHA256":"0b9601594164a62e59135f757ff6214ff1a9f594f9fcb4348b5c5d5c96312209","subject":"bicycle","evidence":"велосипедист"},
  {"id":"gb-understanding-014","promptSHA256":"3f99d64885099c06e47bad17c899472abc73908744ad08c4dba8e7dc5480a5b3","subject":"bicycle","evidence":"велосипедист"},
  {"id":"gb-understanding-015","promptSHA256":"e2a6f943ca6e60938b075f147c86b952b9f1949dbca62f5241ce7b6303974e80","subject":"bicycle","evidence":"велосипедист"},
  {"id":"gb-understanding-021","promptSHA256":"e995be85b106c03fce6d7c31a96f349526543e1f716e972e6ca21e8792dd666a","subject":"parking","evidence":"припаркован"},
  {"id":"gb-understanding-022","promptSHA256":"ae962964a79a7542133113e043e6c2b1de6b46f1c3dd763d5fc2a842332e55b7","subject":"parking","evidence":"припаркован"},
  {"id":"gb-understanding-023","promptSHA256":"eb5265bd791a119584107ebd15f36bf062f97f06d22d0f5b07ff9e8f85670eb9","subject":"parking","evidence":"стоит"},
  {"id":"kz-understanding-004","promptSHA256":"b463dd99622fe63b4ec9d837d8c2628fcf76145a83ee7b336f4a27997211fb1a","subject":"bus","evidence":"трамвай","transportType":"tram"},
  {"id":"kz-understanding-009","promptSHA256":"47efc5669bf6b5ad59bb377f44767b571b6c0c96293a6639c6ae2a72907e6cb2","subject":"pedestrian","evidence":"пешеход"},
  {"id":"kz-understanding-010","promptSHA256":"a46d49eef216cfed4c02b8f6b49a0c18e6f1b3f3da5d984ca46139433e5993f7","subject":"attention","evidence":"обзор"},
  {"id":"kz-understanding-011","promptSHA256":"2a620dee9d11fdb00f21cf220f6eb6d9a9cf96034024362fa47aaa23e38d626f","subject":"pedestrian","evidence":"пешеход"},
  {"id":"kz-understanding-013","promptSHA256":"a9fee9123ade6bbdc704f6af3e444d4f2dd8eba8238b624556322078ca5e1944","subject":"parking","evidence":"остановк"},
  {"id":"kz-understanding-014","promptSHA256":"fc31d39bf93cb3748b34de79c2c48e8a027d500e4c07c1fa2abbde20b5be4239","subject":"parking","evidence":"остановк"},
  {"id":"kz-understanding-016","promptSHA256":"a8cff536cd4ab941658ecf05fe9760f2f64a32c78e9ae3181eb3caba61a89e25","subject":"sign","evidence":"Остановка запрещена","variant":"noStopping"},
  {"id":"kz-understanding-021","promptSHA256":"ed4dd5765df425380d8b5a564bce75faa766bbdd603f4f4525a1c185794ecf14","subject":"headlights","evidence":"дальним","lampSide":"front"},
  {"id":"kz-understanding-022","promptSHA256":"699712ab808a877f5586ed571bcad62e19705c2df912b03c0542fc0f3864d94f","subject":"headlights","evidence":"дальний","lampSide":"front"},
  {"id":"kz-understanding-023","promptSHA256":"430f0183e7eed00c88b72a9d59ba5e9ddcc979ea3005a01a330b3d15443f15f6","subject":"headlights","evidence":"дальний","lampSide":"front"},
  {"id":"kz-understanding-024","promptSHA256":"44d5d9add85b0da870a1412ec1645048ea95ac2cfdcff5bc96fef8bd6f59d5c3","subject":"headlights","evidence":"дальний","lampSide":"front"},
  {"id":"pl-understanding-003","promptSHA256":"a84389d7d8aa04524f93087c01597d2ba75eb461688b6532512aff0b8f6372d9","subject":"bus","evidence":"трамвай","transportType":"tram"},
  {"id":"pl-understanding-013","promptSHA256":"d31c3f504724b2eb14ffadae4d4d9f2f1a8432a27999fb2770ef82528a4371bd","subject":"pedestrian","evidence":"Пешеход"},
  {"id":"pl-understanding-014","promptSHA256":"c15e4dbcfc4fc7252684ad4b5f85dfd693a8640aa5526a9966f6ed2b11f00b66","subject":"pedestrian","evidence":"Пешеход"},
  {"id":"pl-understanding-015","promptSHA256":"57bc445daea2f31333218f6cc30d849881256aa22e8c1622c46baf9921e8fa32","subject":"pedestrian","evidence":"пешеход"},
  {"id":"pl-understanding-016","promptSHA256":"d235c708e175b6d4e9eafe4a98c6d624144c1fdeb4fd595569cc065ed43ef032","subject":"pedestrian","evidence":"человек"},
  {"id":"pl-understanding-017","promptSHA256":"080f28baae96bee7b9c9e2d0bd2f43002e2eb3ab3784ffce8a3140df0e27b215","subject":"speed","evidence":"км/ч"},
  {"id":"pl-understanding-018","promptSHA256":"bb513e15d672e293399020ef1623840ee168dea65babca668ce1d398c46c6abd","subject":"speed","evidence":"км/ч"},
  {"id":"pl-understanding-019","promptSHA256":"c04decb34e194a2e1413c4586722055ab798b8506ac03aac48ec1aaf422e2663","subject":"speed","evidence":"км/ч"},
  {"id":"pl-understanding-020","promptSHA256":"d7acb6a7b21abe593d15e069fc50445a0e9cdbd8d9f926992949ff005de1747c","subject":"speed","evidence":"км/ч"},
  {"id":"pl-understanding-021","promptSHA256":"baa3e2c4c5ad7d8393861423eb3443191288b7abb7c2f1e93abce62e3f1b77ff","subject":"parking","evidence":"останов"},
  {"id":"pl-understanding-022","promptSHA256":"d0b8a95feb0405df0d42b54b8a3f471ca9b16f933abfcc6193192df636dbf5f5","subject":"parking","evidence":"останов"},
  {"id":"pl-understanding-023","promptSHA256":"4faf2afaaa22d27609897a89ae2c0646f4a526c5c0a2a2da3bddbbc9148853cc","subject":"parking","evidence":"останов"},
  {"id":"pl-understanding-024","promptSHA256":"a2fcb273d8c8d162f99683737440757bf6864e1ffee1b3aee9833af38bd738a9","subject":"parking","evidence":"останов"},
  {"id":"ru-understanding-009","promptSHA256":"a6104be0f6954635c06c341ffc37b1a3808bc1379ed99dc21225ff703e5bdff8","subject":"pedestrian","evidence":"Пешеход"},
  {"id":"ru-understanding-010","promptSHA256":"089636f020017eeabc4e54ceab72083e2d33cd375dd3383b8c435fd5e5dd3d5c","subject":"pedestrian","evidence":"Пешеход"},
  {"id":"ru-understanding-011","promptSHA256":"85ea6d52e4e59008785c1574f76f0724e9f8b6de5796b310711461b9d8d0cbbf","subject":"pedestrian","evidence":"пешеход"},
  {"id":"ru-understanding-013","promptSHA256":"097ad5682c74cf0269e7cce35493630bba8de990ec980c01c1917dd5ace4f43d","subject":"parking","evidence":"остановиться"},
  {"id":"ru-understanding-014","promptSHA256":"42e460f495fa42de72b07e2fcd0a1698364e19e9aa62c2cf5e728ff297b3bdae","subject":"parking","evidence":"остановиться"},
  {"id":"ru-understanding-015","promptSHA256":"5d2bb1c8c0e6dfa0b7c132d40f491105fa59d07cedfe68be364796350d4dfbf4","subject":"parking","evidence":"остановиться"},
  {"id":"ru-understanding-016","promptSHA256":"cd1fa365ea6d0b70697a25a4987470247bea442f98032e8a9b26d709bae9ca7a","subject":"parking","evidence":"остановиться"},
  {"id":"ru-understanding-017","promptSHA256":"57f86a51d12c3293ce238d5eb00728e64c3c4b4c8da07dae78e6ad7f28cb982c","subject":"headlights","evidence":"дальним","lampSide":"front"},
  {"id":"ru-understanding-018","promptSHA256":"780d764da97cd516ae5ab6fdd6c78e94df6c517c4b0f5d9cb576abb1d43ca9f2","subject":"headlights","evidence":"дальним","lampSide":"front"},
  {"id":"ru-understanding-019","promptSHA256":"3ae797648028c313f6808d5d7f4771be219a487816e7696dfd93de8defed805e","subject":"headlights","evidence":"дальний","lampSide":"front"},
  {"id":"ru-understanding-020","promptSHA256":"8ebaeb40feab1840f74d2fabc6e19be3ae5b1dff3a2cbf5fe1e42b21bfa20423","subject":"headlights","evidence":"фары","lampSide":"front"},
  {"id":"ru-understanding-021","promptSHA256":"99bb167227f7ab29b9fc8fd0900dba3f9bed5984a3b252d274a7e65d09079f7e","subject":"sign","evidence":"STOP","variant":"stop"},
  {"id":"ru-understanding-022","promptSHA256":"108da40fe7008a905cd8c36beaab785fc53de30a9150ac645efadc202c10f6b6","subject":"sign","evidence":"STOP","variant":"stop"},
  {"id":"ru-understanding-023","promptSHA256":"3921f9fc42671d72d94045364a3673f0a5799f85cb8de6ba360b2ca904364650","subject":"sign","evidence":"Уступить дорогу","variant":"yield"},
  {"id":"ru-understanding-024","promptSHA256":"d2d744cc7367588e09bdc6712fd3ec651c27b5d9c88b95d0ba97e00a11a66e9e","subject":"sign","evidence":"Уступить дорогу","variant":"yield"},
  {"id":"uz-understanding-004","promptSHA256":"b463dd99622fe63b4ec9d837d8c2628fcf76145a83ee7b336f4a27997211fb1a","subject":"bus","evidence":"трамвай","transportType":"tram"},
  {"id":"uz-understanding-009","promptSHA256":"47efc5669bf6b5ad59bb377f44767b571b6c0c96293a6639c6ae2a72907e6cb2","subject":"pedestrian","evidence":"пешеход"},
  {"id":"uz-understanding-010","promptSHA256":"a46d49eef216cfed4c02b8f6b49a0c18e6f1b3f3da5d984ca46139433e5993f7","subject":"attention","evidence":"обзор"},
  {"id":"uz-understanding-011","promptSHA256":"2a620dee9d11fdb00f21cf220f6eb6d9a9cf96034024362fa47aaa23e38d626f","subject":"pedestrian","evidence":"пешеход"},
  {"id":"uz-understanding-013","promptSHA256":"7ac0ef59c162a0ccb3ae638216413ec021d08fc34aca2c51201aaa3ec846bbe7","subject":"parking","evidence":"остановк"},
  {"id":"uz-understanding-014","promptSHA256":"0c3bbf047248e99b0822d19f1e78821f6c5a03c250788e5ed169a12774e6ccd8","subject":"parking","evidence":"остановк"},
  {"id":"uz-understanding-016","promptSHA256":"a8cff536cd4ab941658ecf05fe9760f2f64a32c78e9ae3181eb3caba61a89e25","subject":"sign","evidence":"Остановка запрещена","variant":"noStopping"},
  {"id":"uz-understanding-021","promptSHA256":"ed4dd5765df425380d8b5a564bce75faa766bbdd603f4f4525a1c185794ecf14","subject":"headlights","evidence":"дальним","lampSide":"front"},
  {"id":"uz-understanding-022","promptSHA256":"699712ab808a877f5586ed571bcad62e19705c2df912b03c0542fc0f3864d94f","subject":"headlights","evidence":"дальний","lampSide":"front"},
  {"id":"uz-understanding-023","promptSHA256":"430f0183e7eed00c88b72a9d59ba5e9ddcc979ea3005a01a330b3d15443f15f6","subject":"headlights","evidence":"дальний","lampSide":"front"},
  {"id":"uz-understanding-024","promptSHA256":"44d5d9add85b0da870a1412ec1645048ea95ac2cfdcff5bc96fef8bd6f59d5c3","subject":"headlights","evidence":"дальний","lampSide":"front"}
]
"""#
}
