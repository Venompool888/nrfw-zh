#pragma once

#include <cstddef>
#include <cstdint>
#include <string>
#include <string_view>
#include <unordered_map>
#include <unordered_set>
#include <utility>

namespace nrfw {

struct U16TransparentHash {
    using is_transparent = void;
    size_t operator()(std::u16string_view sv) const noexcept {
        return std::hash<std::u16string_view>{}(sv);
    }
};

struct U16TransparentEq {
    using is_transparent = void;
    bool operator()(std::u16string_view a, std::u16string_view b) const noexcept {
        return a == b;
    }
};

using U16Map = std::unordered_map<std::u16string, std::u16string, U16TransparentHash, U16TransparentEq>;
using U16Set = std::unordered_set<std::u16string, U16TransparentHash, U16TransparentEq>;

struct LocalePatchTables {
    U16Map byId;
    U16Map textAssets;
    U16Map byUiText;
    U16Map byUiNamedText;

    void Clear() {
        byId.clear();
        textAssets.clear();
        byUiText.clear();
        byUiNamedText.clear();
    }
};

struct PatchTables {
    std::string patchVersion;
    U16Map byId;
    U16Map textAssets;
    U16Map byUiText;
    U16Map byUiNamedText;
    LocalePatchTables zhTw;
};

namespace detail {

inline void AppendUtf8CodepointToUtf16(uint32_t cp, std::u16string& out) {
    if ((cp >= 0xD800u && cp <= 0xDFFFu) || cp > 0x10FFFFu) {
        out.push_back(static_cast<char16_t>(0xFFFDu));
    } else if (cp <= 0xFFFFu) {
        out.push_back(static_cast<char16_t>(cp));
    } else {
        cp -= 0x10000u;
        out.push_back(static_cast<char16_t>(0xD800u + (cp >> 10)));
        out.push_back(static_cast<char16_t>(0xDC00u + (cp & 0x3FFu)));
    }
}

inline void Utf8ToUtf16(std::string_view utf8, std::u16string& out) {
    out.clear();
    if (out.capacity() < utf8.size()) {
        out.reserve(utf8.size());
    }
    const size_t n = utf8.size();
    size_t i = 0;
    while (i < n) {
        uint8_t c0 = static_cast<uint8_t>(utf8[i]);
        if (c0 < 0x80u) {
            out.push_back(static_cast<char16_t>(c0));
            ++i;
        } else if (c0 >= 0xC2u && c0 <= 0xDFu) {
            if (i + 1 >= n) {
                out.push_back(static_cast<char16_t>(0xFFFDu));
                ++i;
                break;
            }
            uint8_t c1 = static_cast<uint8_t>(utf8[i + 1]);
            if ((c1 & 0xC0u) != 0x80u) {
                out.push_back(static_cast<char16_t>(0xFFFDu));
                ++i;
                continue;
            }
            uint32_t cp = (static_cast<uint32_t>(c0 & 0x1Fu) << 6) | static_cast<uint32_t>(c1 & 0x3Fu);
            AppendUtf8CodepointToUtf16(cp, out);
            i += 2;
        } else if (c0 >= 0xE0u && c0 <= 0xEFu) {
            if (i + 1 >= n) {
                out.push_back(static_cast<char16_t>(0xFFFDu));
                ++i;
                break;
            }
            uint8_t c1 = static_cast<uint8_t>(utf8[i + 1]);
            bool c1Valid = false;
            if (c0 == 0xE0u) {
                c1Valid = (c1 >= 0xA0u && c1 <= 0xBFu);
            } else if (c0 == 0xEDu) {
                c1Valid = (c1 >= 0x80u && c1 <= 0x9Fu);
            } else {
                c1Valid = (c1 >= 0x80u && c1 <= 0xBFu);
            }
            if (!c1Valid) {
                out.push_back(static_cast<char16_t>(0xFFFDu));
                ++i;
                continue;
            }
            if (i + 2 >= n) {
                out.push_back(static_cast<char16_t>(0xFFFDu));
                i += 2;
                break;
            }
            uint8_t c2 = static_cast<uint8_t>(utf8[i + 2]);
            if ((c2 & 0xC0u) != 0x80u) {
                out.push_back(static_cast<char16_t>(0xFFFDu));
                i += 2;
                continue;
            }
            uint32_t cp = (static_cast<uint32_t>(c0 & 0x0Fu) << 12) |
                          (static_cast<uint32_t>(c1 & 0x3Fu) << 6) |
                          static_cast<uint32_t>(c2 & 0x3Fu);
            AppendUtf8CodepointToUtf16(cp, out);
            i += 3;
        } else if (c0 >= 0xF0u && c0 <= 0xF4u) {
            if (i + 1 >= n) {
                out.push_back(static_cast<char16_t>(0xFFFDu));
                ++i;
                break;
            }
            uint8_t c1 = static_cast<uint8_t>(utf8[i + 1]);
            bool c1Valid = false;
            if (c0 == 0xF0u) {
                c1Valid = (c1 >= 0x90u && c1 <= 0xBFu);
            } else if (c0 == 0xF4u) {
                c1Valid = (c1 >= 0x80u && c1 <= 0x8Fu);
            } else {
                c1Valid = (c1 >= 0x80u && c1 <= 0xBFu);
            }
            if (!c1Valid) {
                out.push_back(static_cast<char16_t>(0xFFFDu));
                ++i;
                continue;
            }
            if (i + 2 >= n) {
                out.push_back(static_cast<char16_t>(0xFFFDu));
                i += 2;
                break;
            }
            uint8_t c2 = static_cast<uint8_t>(utf8[i + 2]);
            if ((c2 & 0xC0u) != 0x80u) {
                out.push_back(static_cast<char16_t>(0xFFFDu));
                i += 2;
                continue;
            }
            if (i + 3 >= n) {
                out.push_back(static_cast<char16_t>(0xFFFDu));
                i += 3;
                break;
            }
            uint8_t c3 = static_cast<uint8_t>(utf8[i + 3]);
            if ((c3 & 0xC0u) != 0x80u) {
                out.push_back(static_cast<char16_t>(0xFFFDu));
                i += 3;
                continue;
            }
            uint32_t cp = (static_cast<uint32_t>(c0 & 0x07u) << 18) |
                          (static_cast<uint32_t>(c1 & 0x3Fu) << 12) |
                          (static_cast<uint32_t>(c2 & 0x3Fu) << 6) |
                          static_cast<uint32_t>(c3 & 0x3Fu);
            AppendUtf8CodepointToUtf16(cp, out);
            i += 4;
        } else {
            out.push_back(static_cast<char16_t>(0xFFFDu));
            ++i;
        }
    }
}

inline std::u16string Utf8ToUtf16(const std::string& utf8) {
    std::u16string out;
    Utf8ToUtf16(std::string_view(utf8), out);
    return out;
}

class JsonCursor {
public:
    static constexpr int kMaxDepth = 256;

    JsonCursor(const char* data, size_t size)
        : p_(data && size > 0 ? data : nullptr),
          end_(data && size > 0 ? data + size : nullptr) {
        if (p_ && size >= 3 && static_cast<uint8_t>(p_[0]) == 0xEF &&
            static_cast<uint8_t>(p_[1]) == 0xBB && static_cast<uint8_t>(p_[2]) == 0xBF) {
            p_ += 3;
        }
    }

    bool AtEnd() const {
        return p_ == end_;
    }

    void SkipWs() {
        while (p_ < end_) {
            char c = *p_;
            if (c == ' ' || c == '\t' || c == '\r' || c == '\n') {
                ++p_;
            } else {
                break;
            }
        }
    }

    bool Consume(char expected) {
        SkipWs();
        if (p_ < end_ && *p_ == expected) {
            ++p_;
            return true;
        }
        return false;
    }

    char Peek() {
        SkipWs();
        return p_ < end_ ? *p_ : '\0';
    }

    bool ParseHex4(uint16_t& outVal) {
        if (p_ + 4 > end_) {
            return false;
        }
        uint16_t v = 0;
        for (int i = 0; i < 4; ++i) {
            char c = p_[i];
            uint16_t d = 0;
            if (c >= '0' && c <= '9') {
                d = static_cast<uint16_t>(c - '0');
            } else if (c >= 'a' && c <= 'f') {
                d = static_cast<uint16_t>(10 + (c - 'a'));
            } else if (c >= 'A' && c <= 'F') {
                d = static_cast<uint16_t>(10 + (c - 'A'));
            } else {
                return false;
            }
            v = static_cast<uint16_t>((v << 4) | d);
        }
        p_ += 4;
        outVal = v;
        return true;
    }

    static void AppendCodepointUtf8(uint32_t cp, std::string& out) {
        if (cp <= 0x7Fu) {
            out.push_back(static_cast<char>(cp));
        } else if (cp <= 0x7FFu) {
            out.push_back(static_cast<char>(0xC0u | (cp >> 6)));
            out.push_back(static_cast<char>(0x80u | (cp & 0x3Fu)));
        } else if (cp <= 0xFFFFu) {
            out.push_back(static_cast<char>(0xE0u | (cp >> 12)));
            out.push_back(static_cast<char>(0x80u | ((cp >> 6) & 0x3Fu)));
            out.push_back(static_cast<char>(0x80u | (cp & 0x3Fu)));
        } else {
            out.push_back(static_cast<char>(0xF0u | (cp >> 18)));
            out.push_back(static_cast<char>(0x80u | ((cp >> 12) & 0x3Fu)));
            out.push_back(static_cast<char>(0x80u | ((cp >> 6) & 0x3Fu)));
            out.push_back(static_cast<char>(0x80u | (cp & 0x3Fu)));
        }
    }

    bool ParseStringUtf8(std::string& out) {
        SkipWs();
        if (p_ >= end_ || *p_ != '"') {
            return false;
        }
        ++p_;
        out.clear();
        while (p_ < end_) {
            char c = *p_++;
            if (c == '"') {
                return true;
            }
            if (static_cast<uint8_t>(c) < 0x20u) {
                return false;
            }
            if (c == '\\') {
                if (p_ >= end_) {
                    return false;
                }
                char esc = *p_++;
                switch (esc) {
                    case '"': out.push_back('"'); break;
                    case '\\': out.push_back('\\'); break;
                    case '/': out.push_back('/'); break;
                    case 'b': out.push_back('\b'); break;
                    case 'f': out.push_back('\f'); break;
                    case 'n': out.push_back('\n'); break;
                    case 'r': out.push_back('\r'); break;
                    case 't': out.push_back('\t'); break;
                    case 'u': {
                        uint16_t u1 = 0;
                        if (!ParseHex4(u1)) {
                            return false;
                        }
                        if (u1 >= 0xDC00u && u1 <= 0xDFFFu) {
                            return false;
                        }
                        if (u1 >= 0xD800u && u1 <= 0xDBFFu) {
                            if (p_ + 6 > end_ || p_[0] != '\\' || p_[1] != 'u') {
                                return false;
                            }
                            p_ += 2;
                            uint16_t u2 = 0;
                            if (!ParseHex4(u2) || u2 < 0xDC00u || u2 > 0xDFFFu) {
                                return false;
                            }
                            uint32_t cp = 0x10000u + (((u1 - 0xD800u) << 10) | (u2 - 0xDC00u));
                            AppendCodepointUtf8(cp, out);
                        } else {
                            AppendCodepointUtf8(u1, out);
                        }
                        break;
                    }
                    default:
                        return false;
                }
            } else {
                out.push_back(c);
            }
        }
        return false;
    }

    bool ParseUnsignedIntDigits(std::string& outDigits) {
        SkipWs();
        outDigits.clear();
        if (p_ >= end_ || *p_ < '0' || *p_ > '9') {
            return false;
        }
        const char* start = p_;
        while (p_ < end_ && *p_ >= '0' && *p_ <= '9') {
            ++p_;
        }
        if (p_ < end_ && (*p_ == '.' || *p_ == 'e' || *p_ == 'E')) {
            return false;
        }
        size_t len = static_cast<size_t>(p_ - start);
        if (len == 0 || len > 16u || *start == '0') {
            return false;
        }
        outDigits.assign(start, len);
        return true;
    }

    bool SkipValue(int depth = 0) {
        if (depth >= kMaxDepth) {
            return false;
        }
        SkipWs();
        if (p_ >= end_) {
            return false;
        }
        char c = *p_;
        if (c == '"') {
            std::string dummy;
            return ParseStringUtf8(dummy);
        }
        if (c == '{') {
            ++p_;
            if (Peek() == '}') {
                ++p_;
                return true;
            }
            std::string key;
            while (true) {
                if (!ParseStringUtf8(key)) return false;
                if (!Consume(':')) return false;
                if (!SkipValue(depth + 1)) return false;
                char next = Peek();
                if (next == ',') {
                    ++p_;
                    continue;
                }
                if (next == '}') {
                    ++p_;
                    return true;
                }
                return false;
            }
        }
        if (c == '[') {
            ++p_;
            if (Peek() == ']') {
                ++p_;
                return true;
            }
            while (true) {
                if (!SkipValue(depth + 1)) return false;
                char next = Peek();
                if (next == ',') {
                    ++p_;
                    continue;
                }
                if (next == ']') {
                    ++p_;
                    return true;
                }
                return false;
            }
        }
        if (c == 't' && p_ + 4 <= end_ && p_[1] == 'r' && p_[2] == 'u' && p_[3] == 'e') {
            p_ += 4;
            return true;
        }
        if (c == 'f' && p_ + 5 <= end_ && p_[1] == 'a' && p_[2] == 'l' && p_[3] == 's' && p_[4] == 'e') {
            p_ += 5;
            return true;
        }
        if (c == 'n' && p_ + 4 <= end_ && p_[1] == 'u' && p_[2] == 'l' && p_[3] == 'l') {
            p_ += 4;
            return true;
        }
        if (c == '-' || (c >= '0' && c <= '9')) {
            if (*p_ == '-') ++p_;
            if (p_ >= end_ || *p_ < '0' || *p_ > '9') return false;
            while (p_ < end_ && *p_ >= '0' && *p_ <= '9') ++p_;
            if (p_ < end_ && *p_ == '.') {
                ++p_;
                if (p_ >= end_ || *p_ < '0' || *p_ > '9') return false;
                while (p_ < end_ && *p_ >= '0' && *p_ <= '9') ++p_;
            }
            if (p_ < end_ && (*p_ == 'e' || *p_ == 'E')) {
                ++p_;
                if (p_ < end_ && (*p_ == '+' || *p_ == '-')) ++p_;
                if (p_ >= end_ || *p_ < '0' || *p_ > '9') return false;
                while (p_ < end_ && *p_ >= '0' && *p_ <= '9') ++p_;
            }
            return true;
        }
        return false;
    }

    bool ParseStringMap(U16Map& outMap, int depth = 1) {
        if (!Consume('{')) {
            return false;
        }
        if (Peek() == '}') {
            ++p_;
            return true;
        }
        std::string keyUtf8;
        std::string valUtf8;
        std::u16string keyU16;
        std::u16string valU16;
        while (true) {
            if (!ParseStringUtf8(keyUtf8)) return false;
            if (!Consume(':')) return false;
            if (Peek() == '"') {
                if (!ParseStringUtf8(valUtf8)) return false;
                if (!keyUtf8.empty() && !valUtf8.empty()) {
                    Utf8ToUtf16(keyUtf8, keyU16);
                    Utf8ToUtf16(valUtf8, valU16);
                    if (!keyU16.empty() && !valU16.empty()) {
                        outMap.insert_or_assign(std::move(keyU16), std::move(valU16));
                    }
                }
            } else {
                if (!SkipValue(depth + 1)) return false;
            }
            char next = Peek();
            if (next == ',') {
                ++p_;
                continue;
            }
            if (next == '}') {
                ++p_;
                return true;
            }
            return false;
        }
    }

    bool ParseLocaleObject(LocalePatchTables& outLoc, int depth = 1) {
        if (!Consume('{')) {
            return false;
        }
        if (Peek() == '}') {
            ++p_;
            return true;
        }
        std::string key;
        while (true) {
            if (!ParseStringUtf8(key)) {
                return false;
            }
            if (!Consume(':')) {
                return false;
            }
            if (key == "by_id") {
                if (!ParseStringMap(outLoc.byId, depth + 1)) {
                    return false;
                }
            } else if (key == "text_assets") {
                if (!ParseStringMap(outLoc.textAssets, depth + 1)) {
                    return false;
                }
            } else if (key == "by_ui_text") {
                if (!ParseStringMap(outLoc.byUiText, depth + 1)) {
                    return false;
                }
            } else if (key == "by_ui_named_text") {
                if (!ParseStringMap(outLoc.byUiNamedText, depth + 1)) {
                    return false;
                }
            } else {
                if (!SkipValue(depth + 1)) {
                    return false;
                }
            }
            char next = Peek();
            if (next == ',') {
                ++p_;
                continue;
            }
            if (next == '}') {
                ++p_;
                return true;
            }
            return false;
        }
    }

private:
    const char* p_;
    const char* end_;
};

}  // namespace detail

inline bool ParseRuntimePatchJson(const char* data, size_t size, PatchTables& out) {
    out.patchVersion.clear();
    out.byId.clear();
    out.textAssets.clear();
    out.byUiText.clear();
    out.byUiNamedText.clear();
    out.zhTw.Clear();

    if (!data || size == 0) {
        return false;
    }

    detail::JsonCursor cur(data, size);
    if (!cur.Consume('{')) {
        return false;
    }
    if (cur.Peek() == '}') {
        if (!cur.Consume('}')) {
            return false;
        }
        cur.SkipWs();
        return cur.AtEnd();
    }

    std::string key;
    while (true) {
        if (!cur.ParseStringUtf8(key)) {
            return false;
        }
        if (!cur.Consume(':')) {
            return false;
        }
        if (key == "patch_version") {
            if (cur.Peek() != '"') {
                return false;
            }
            if (!cur.ParseStringUtf8(out.patchVersion)) {
                return false;
            }
        } else if (key == "by_id") {
            if (!cur.ParseStringMap(out.byId, 1)) {
                return false;
            }
        } else if (key == "text_assets") {
            if (!cur.ParseStringMap(out.textAssets, 1)) {
                return false;
            }
        } else if (key == "by_ui_text") {
            if (!cur.ParseStringMap(out.byUiText, 1)) {
                return false;
            }
        } else if (key == "by_ui_named_text") {
            if (!cur.ParseStringMap(out.byUiNamedText, 1)) {
                return false;
            }
        } else if (key == "zh_tw") {
            if (!cur.ParseLocaleObject(out.zhTw, 1)) {
                return false;
            }
        } else {
            if (!cur.SkipValue(1)) {
                return false;
            }
        }
        char next = cur.Peek();
        if (next == ',') {
            cur.Consume(',');
            continue;
        }
        if (next == '}') {
            if (!cur.Consume('}')) {
                return false;
            }
            cur.SkipWs();
            return cur.AtEnd();
        }
        return false;
    }
}

inline bool ParseBuildVersionBuildId(const char* data, size_t size, std::string& outDigits) {
    outDigits.clear();
    if (!data || size == 0) {
        return false;
    }
    detail::JsonCursor cur(data, size);
    if (!cur.Consume('{')) {
        return false;
    }
    if (cur.Peek() == '}') {
        cur.Consume('}');
        cur.SkipWs();
        return false;
    }

    std::string key;
    while (true) {
        if (!cur.ParseStringUtf8(key)) {
            outDigits.clear();
            return false;
        }
        if (!cur.Consume(':')) {
            outDigits.clear();
            return false;
        }
        if (key == "BuildID") {
            if (!cur.ParseUnsignedIntDigits(outDigits)) {
                outDigits.clear();
                return false;
            }
        } else {
            if (!cur.SkipValue(1)) {
                outDigits.clear();
                return false;
            }
        }
        char next = cur.Peek();
        if (next == ',') {
            cur.Consume(',');
            continue;
        }
        if (next == '}') {
            if (!cur.Consume('}')) {
                outDigits.clear();
                return false;
            }
            cur.SkipWs();
            if (!cur.AtEnd()) {
                outDigits.clear();
                return false;
            }
            return !outDigits.empty();
        }
        outDigits.clear();
        return false;
    }
}

}  // namespace nrfw
