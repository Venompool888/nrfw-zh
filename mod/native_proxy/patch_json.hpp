#pragma once

#include <cstddef>
#include <cstdint>
#include <string>
#include <string_view>
#include <unordered_map>
#include <unordered_set>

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

struct PatchTables {
    U16Map byId;
    U16Map textAssets;
    U16Map byUiText;
    U16Map byUiNamedText;
};

namespace detail {

inline void AppendUtf8CodepointToUtf16(uint32_t cp, std::u16string& out) {
    if (cp <= 0xFFFFu) {
        out.push_back(static_cast<char16_t>(cp));
    } else if (cp <= 0x10FFFFu) {
        cp -= 0x10000u;
        out.push_back(static_cast<char16_t>(0xD800u + (cp >> 10)));
        out.push_back(static_cast<char16_t>(0xDC00u + (cp & 0x3FFu)));
    } else {
        out.push_back(static_cast<char16_t>(0xFFFDu));
    }
}

inline std::u16string Utf8ToUtf16(const std::string& utf8) {
    std::u16string out;
    out.reserve(utf8.size());
    const size_t n = utf8.size();
    size_t i = 0;
    while (i < n) {
        uint8_t c0 = static_cast<uint8_t>(utf8[i]);
        if (c0 < 0x80u) {
            out.push_back(static_cast<char16_t>(c0));
            ++i;
        } else if ((c0 & 0xE0u) == 0xC0u && i + 1 < n) {
            uint8_t c1 = static_cast<uint8_t>(utf8[i + 1]);
            uint32_t cp = ((c0 & 0x1Fu) << 6) | (c1 & 0x3Fu);
            AppendUtf8CodepointToUtf16(cp, out);
            i += 2;
        } else if ((c0 & 0xF0u) == 0xE0u && i + 2 < n) {
            uint8_t c1 = static_cast<uint8_t>(utf8[i + 1]);
            uint8_t c2 = static_cast<uint8_t>(utf8[i + 2]);
            uint32_t cp = ((c0 & 0x0Fu) << 12) | ((c1 & 0x3Fu) << 6) | (c2 & 0x3Fu);
            AppendUtf8CodepointToUtf16(cp, out);
            i += 3;
        } else if ((c0 & 0xF8u) == 0xF0u && i + 3 < n) {
            uint8_t c1 = static_cast<uint8_t>(utf8[i + 1]);
            uint8_t c2 = static_cast<uint8_t>(utf8[i + 2]);
            uint8_t c3 = static_cast<uint8_t>(utf8[i + 3]);
            uint32_t cp = ((c0 & 0x07u) << 18) | ((c1 & 0x3Fu) << 12) | ((c2 & 0x3Fu) << 6) | (c3 & 0x3Fu);
            AppendUtf8CodepointToUtf16(cp, out);
            i += 4;
        } else {
            out.push_back(static_cast<char16_t>(0xFFFDu));
            ++i;
        }
    }
    return out;
}

class JsonCursor {
public:
    JsonCursor(const char* data, size_t size) : p_(data), end_(data + size) {
        if (size >= 3 && static_cast<uint8_t>(p_[0]) == 0xEF &&
            static_cast<uint8_t>(p_[1]) == 0xBB && static_cast<uint8_t>(p_[2]) == 0xBF) {
            p_ += 3;
        }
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
                        if (u1 >= 0xD800u && u1 <= 0xDBFFu && p_ + 6 <= end_ && p_[0] == '\\' && p_[1] == 'u') {
                            const char* saved = p_;
                            p_ += 2;
                            uint16_t u2 = 0;
                            if (ParseHex4(u2) && u2 >= 0xDC00u && u2 <= 0xDFFFu) {
                                uint32_t cp = 0x10000u + (((u1 - 0xD800u) << 10) | (u2 - 0xDC00u));
                                AppendCodepointUtf8(cp, out);
                            } else {
                                p_ = saved;
                                AppendCodepointUtf8(u1, out);
                            }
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

    bool SkipValue() {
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
                if (!SkipValue()) return false;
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
                if (!SkipValue()) return false;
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

    bool ParseStringMap(U16Map& outMap) {
        if (!Consume('{')) {
            return false;
        }
        if (Peek() == '}') {
            ++p_;
            return true;
        }
        std::string keyUtf8;
        std::string valUtf8;
        while (true) {
            if (!ParseStringUtf8(keyUtf8)) return false;
            if (!Consume(':')) return false;
            if (Peek() == '"') {
                if (!ParseStringUtf8(valUtf8)) return false;
                if (!keyUtf8.empty() && !valUtf8.empty()) {
                    outMap[Utf8ToUtf16(keyUtf8)] = Utf8ToUtf16(valUtf8);
                }
            } else {
                if (!SkipValue()) return false;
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
    out.byId.clear();
    out.textAssets.clear();
    out.byUiText.clear();
    out.byUiNamedText.clear();

    detail::JsonCursor cur(data, size);
    if (!cur.Consume('{')) {
        return false;
    }
    if (cur.Peek() == '}') {
        return true;
    }

    std::string key;
    while (true) {
        if (!cur.ParseStringUtf8(key)) {
            return false;
        }
        if (!cur.Consume(':')) {
            return false;
        }
        if (key == "by_id") {
            if (!cur.ParseStringMap(out.byId)) {
                return false;
            }
        } else if (key == "text_assets") {
            if (!cur.ParseStringMap(out.textAssets)) {
                return false;
            }
        } else if (key == "by_ui_text") {
            if (!cur.ParseStringMap(out.byUiText)) {
                return false;
            }
        } else if (key == "by_ui_named_text") {
            if (!cur.ParseStringMap(out.byUiNamedText)) {
                return false;
            }
        } else {
            if (!cur.SkipValue()) {
                return false;
            }
        }
        char next = cur.Peek();
        if (next == ',') {
            cur.Consume(',');
            continue;
        }
        if (next == '}') {
            return true;
        }
        return false;
    }
}

}  // namespace nrfw
