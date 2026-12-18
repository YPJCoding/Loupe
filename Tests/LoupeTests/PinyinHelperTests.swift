import LoupeCore
import Testing

struct PinyinHelperTests {
    @Test func chineseNames() {
        #expect(PinyinHelper.full("微信") == "weixin")
        #expect(PinyinHelper.initials("微信") == "wx")
        #expect(PinyinHelper.initials("网易云音乐") == "wyyyl")
        #expect(PinyinHelper.full("微信（测试版）") == "weixinceshiban")
    }

    @Test func englishNames() {
        #expect(PinyinHelper.initials("Visual Studio Code") == "vsc")
        #expect(PinyinHelper.initials("WeChat") == "wc")
        #expect(PinyinHelper.initials("Activity Monitor") == "am")
        #expect(PinyinHelper.initials("URLSession") == "us")
        #expect(PinyinHelper.initials("Mac微信助手") == "mwxzs")
    }

    @Test func boundaryAndSpecialCharacters() {
        #expect(PinyinHelper.full("") == "")
        #expect(PinyinHelper.initials("") == "")
        #expect(PinyinHelper.full("   ") == "")
        #expect(PinyinHelper.initials("   ") == "")
        #expect(PinyinHelper.full("🎉🚀---") == "")
        #expect(PinyinHelper.initials("🎉🚀---") == "")
        #expect(PinyinHelper.full("Café 2.0") == "cafe20")
        #expect(PinyinHelper.initials("Café 2.0") == "c20")

        let analysis = PinyinHelper.analyze("微信")
        #expect(analysis.full == PinyinHelper.full("微信"))
        #expect(analysis.initials == PinyinHelper.initials("微信"))
    }
}
