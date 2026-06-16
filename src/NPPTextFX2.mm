/*
 * NPPTextFX2 — macOS port of the TextFX plugin for Notepad++
 * Original: (C) 2005-2007 Chris Severance, adapted by Karlheinz Graf
 * macOS port: 2026
 *
 * A comprehensive text transformation toolkit providing case conversion,
 * HTML encoding/decoding, quote manipulation, number base conversion,
 * line operations, sorting, and many more text processing functions.
 *
 * License: GPLv2+
 */

#include "NppPluginInterfaceMac.h"
#include "Scintilla.h"
#import <Cocoa/Cocoa.h>

#include <string>
#include <vector>
#include <algorithm>
#include <sstream>
#include <cstring>
#include <cstdlib>
#include <cmath>
#include <cctype>
#include <numeric>
#include <set>
#include <map>
#include <regex>
#include <iomanip>
#include <functional>
#include <fstream>
#include <random>

// ============================================================================
// Plugin globals
// ============================================================================

static const char *PLUGIN_NAME = "TextFX";
static NppData nppData;

// Forward declarations for all menu commands
static void pfconvert1q2q();
static void pfconvert2q1q();
static void pfconvertqtswap();
static void pfconvertqtdrop();
static void pfconvertescapesq();
static void pfconvertescape1qs1q();
static void pfconvertescape1qsq();
static void pfconvertescapeboth();
static void pfconvertunescapesq();
static void pfconvertunescapes1q1q();
static void pfconvertunescapesq1q();
static void pfconvertunescapeboth();
static void pfconvertescape2q22q();
static void pfconvertescape1q22q();
static void pfconvertunescape22q2q();
static void pfconvertunescape22q1q();
static void pfconvertuppercase();
static void pfconvertlowercase();
static void pfconvertpropercase();
static void pfconvertsentencecase();
static void pfconvertinvertcase();
static void pfzapspace();
static void pfzapnonprint();
static void pfencodeHTML();
static void pfencodeURIcomponent();
static void pfdecodeURIcomponent();
static void pfstripHTMLtags();
static void pfstripHTMLnotabs();
static void pfrot13();
static void pfconvertdecimal2binary();
static void pfconvertdecimal2octal();
static void pfconvertdecimal2hex();
static void pfconverthex2decimal();
static void pfconvertoctal2decimal();
static void pfconvertbinary2decimal();
static void pfconvertcnum2decimal();
static void pftohex16();
static void pftohex32();
static void pftohex64();
static void pftohex128();
static void pffromhex();
static void pfhexbyterunstolittlendian2();
static void pfhexbyterunstolittlendian4();
static void pflittlendiantohexbyteruns();
static void pfwordcount();
static void pfinsertlinenumbers();
static void pfdeletefirstword();
static void pfinsertruler();
static void pfqsortlinesc();
static void pfqsortlinesnc();
static void pfunwraptext();
static void pfrewraptext();
static void pflineupcomma();
static void pflineupequals();
static void pflineupclipboard();
static void pftrimtrailingspace();
static void pfdeleteblanklines();
static void pfdeleteblanklines2();
static void pfreindentcode();
static void pfspace2tabs();
static void pfindentlines();
static void pfindentlinessurround();
static void pfprepostpendlines();
static void pfaddup();
static void pfbase64decode();
static void pfbase64encode();
static void pfascii2EBCDIC();
static void pfEBCDIC2ascii();
static void pfinsertShortDateTime();
static void pfinsertLongDateTime();
static void pfemptyundobuffer();
static void pfsplitlinesatchvb();
static void pfsplitlinesatchc();
static void pfDuplicateLineOrBlock();
static void pfMarkWordFindReverse();
static void pfMarkWordFindForward();
static void pfabout();
static void pfSeparator() {} // dummy for separator

static const int NB_FUNC = 133;
static FuncItem funcItem[NB_FUNC];

// ============================================================================
// Helpers
// ============================================================================

static NppHandle getCurScintilla() {
    int which = -1;
    nppData._sendMessage(nppData._nppHandle, NPPM_GETCURRENTSCINTILLA, 0, (intptr_t)&which);
    if (which == -1) return 0;
    return (which == 0) ? nppData._scintillaMainHandle : nppData._scintillaSecondHandle;
}

static intptr_t sci(NppHandle h, uint32_t msg, uintptr_t w = 0, intptr_t l = 0) {
    return nppData._sendMessage(h, msg, w, l);
}

// Get selected text, or entire document if nothing selected
static std::string getTextOrSelection(NppHandle h, bool &wasSelection) {
    intptr_t selLen = sci(h, SCI_GETSELTEXT, 0, 0);
    if (selLen > 1) {
        wasSelection = true;
        std::string buf(selLen, '\0');
        sci(h, SCI_GETSELTEXT, 0, (intptr_t)buf.data());
        buf.resize(strlen(buf.c_str()));
        return buf;
    }
    wasSelection = false;
    intptr_t docLen = sci(h, SCI_GETLENGTH, 0, 0);
    if (docLen <= 0) return "";
    std::string buf(docLen + 1, '\0');
    sci(h, SCI_GETTEXT, docLen + 1, (intptr_t)buf.data());
    buf.resize(docLen);
    return buf;
}

// Replace text: if wasSelection, replace selection; else replace all
static void replaceText(NppHandle h, bool wasSelection, const std::string &text) {
    if (wasSelection) {
        sci(h, SCI_REPLACESEL, 0, (intptr_t)text.c_str());
    } else {
        intptr_t curPos = sci(h, SCI_GETCURRENTPOS, 0, 0);
        sci(h, SCI_SETTEXT, 0, (intptr_t)text.c_str());
        intptr_t newLen = sci(h, SCI_GETLENGTH, 0, 0);
        if (curPos > newLen) curPos = newLen;
        sci(h, SCI_SETSEL, curPos, curPos);
    }
}

// Get just the selection (empty string if none)
static std::string getSelection(NppHandle h) {
    intptr_t selLen = sci(h, SCI_GETSELTEXT, 0, 0);
    if (selLen <= 1) return "";
    std::string buf(selLen, '\0');
    sci(h, SCI_GETSELTEXT, 0, (intptr_t)buf.data());
    buf.resize(strlen(buf.c_str()));
    return buf;
}

// Split string into lines preserving EOL type
static std::vector<std::string> splitLines(const std::string &text) {
    std::vector<std::string> lines;
    size_t start = 0;
    for (size_t i = 0; i < text.size(); i++) {
        if (text[i] == '\r') {
            if (i + 1 < text.size() && text[i + 1] == '\n') {
                lines.push_back(text.substr(start, i - start));
                start = i + 2;
                i++;
            } else {
                lines.push_back(text.substr(start, i - start));
                start = i + 1;
            }
        } else if (text[i] == '\n') {
            lines.push_back(text.substr(start, i - start));
            start = i + 1;
        }
    }
    if (start <= text.size()) {
        lines.push_back(text.substr(start));
    }
    return lines;
}

static std::string getEolStr(NppHandle h) {
    int eol = (int)sci(h, SCI_GETEOLMODE, 0, 0);
    switch (eol) {
        case 0: return "\r\n"; // CRLF
        case 1: return "\r";   // CR
        case 2: return "\n";   // LF
        default: return "\n";
    }
}

static std::string joinLines(const std::vector<std::string> &lines, const std::string &eol) {
    std::string result;
    for (size_t i = 0; i < lines.size(); i++) {
        if (i > 0) result += eol;
        result += lines[i];
    }
    return result;
}

// The host's plugin config dir (NPPM_GETPLUGINSCONFIGDIR), for the About-dialog
// logo. Falls back to the macOS app-support base, never a hardcoded dot-folder.
static NSString *pluginConfigDir() {
    char buf[1024] = {};
    nppData._sendMessage(nppData._nppHandle, NPPM_GETPLUGINSCONFIGDIR,
                         (uintptr_t)sizeof(buf), (intptr_t)buf);
    if (buf[0] != '\0') return [NSString stringWithUTF8String:buf];
    return [NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory,
                NSUserDomainMask, YES).firstObject
                stringByAppendingPathComponent:@"Nextpad++/plugins/Config"];
}

static void showAlert(const std::string &title, const std::string &msg) {
    @autoreleasepool {
        NSAlert *alert = [[NSAlert alloc] init];
        alert.messageText = [NSString stringWithUTF8String:title.c_str()];
        alert.informativeText = [NSString stringWithUTF8String:msg.c_str()];
        alert.icon = [[NSImage alloc] initWithContentsOfFile:[pluginConfigDir() stringByAppendingPathComponent:@"logo100px.png"]];
        [alert addButtonWithTitle:@"OK"];
        [alert runModal];
    }
}

static std::string getClipboardText() {
    @autoreleasepool {
        NSPasteboard *pb = [NSPasteboard generalPasteboard];
        NSString *s = [pb stringForType:NSPasteboardTypeString];
        if (s) return std::string([s UTF8String]);
    }
    return "";
}

// ============================================================================
// Quote conversion helpers
// ============================================================================

static std::string replaceAllOccurrences(const std::string &str, const std::string &from, const std::string &to) {
    if (from.empty()) return str;
    std::string result;
    size_t pos = 0, prev = 0;
    while ((pos = str.find(from, prev)) != std::string::npos) {
        result.append(str, prev, pos - prev);
        result.append(to);
        prev = pos + from.size();
    }
    result.append(str, prev, std::string::npos);
    return result;
}

static void doSimpleReplace(const std::string &from, const std::string &to) {
    NppHandle h = getCurScintilla();
    if (!h) return;
    bool wasSel;
    std::string text = getTextOrSelection(h, wasSel);
    if (text.empty()) return;
    std::string result = replaceAllOccurrences(text, from, to);
    replaceText(h, wasSel, result);
}

// Swap two characters in text (for quote swapping)
static void doCharSwap(const std::string &chars, const std::string &replacements) {
    NppHandle h = getCurScintilla();
    if (!h) return;
    bool wasSel;
    std::string text = getTextOrSelection(h, wasSel);
    if (text.empty()) return;
    std::string result = text;
    for (size_t i = 0; i < result.size(); i++) {
        for (size_t j = 0; j < chars.size() && j < replacements.size(); j++) {
            if (result[i] == chars[j]) {
                result[i] = replacements[j];
                break;
            }
        }
    }
    replaceText(h, wasSel, result);
}

// Drop specified quote characters
static void doCharDrop(const std::string &chars) {
    NppHandle h = getCurScintilla();
    if (!h) return;
    bool wasSel;
    std::string text = getTextOrSelection(h, wasSel);
    if (text.empty()) return;
    std::string result;
    result.reserve(text.size());
    for (char c : text) {
        bool drop = false;
        for (char d : chars) {
            if (c == d) { drop = true; break; }
        }
        if (!drop) result += c;
    }
    replaceText(h, wasSel, result);
}

// ============================================================================
// Case conversion
// ============================================================================

static void doUpperCase() {
    NppHandle h = getCurScintilla();
    if (!h) return;
    bool wasSel;
    std::string text = getTextOrSelection(h, wasSel);
    if (text.empty()) return;
    @autoreleasepool {
        NSString *ns = [NSString stringWithUTF8String:text.c_str()];
        NSString *upper = [ns uppercaseString];
        replaceText(h, wasSel, std::string([upper UTF8String]));
    }
}

static void doLowerCase() {
    NppHandle h = getCurScintilla();
    if (!h) return;
    bool wasSel;
    std::string text = getTextOrSelection(h, wasSel);
    if (text.empty()) return;
    @autoreleasepool {
        NSString *ns = [NSString stringWithUTF8String:text.c_str()];
        NSString *lower = [ns lowercaseString];
        replaceText(h, wasSel, std::string([lower UTF8String]));
    }
}

static void doProperCase() {
    NppHandle h = getCurScintilla();
    if (!h) return;
    bool wasSel;
    std::string text = getTextOrSelection(h, wasSel);
    if (text.empty()) return;
    @autoreleasepool {
        NSString *ns = [NSString stringWithUTF8String:text.c_str()];
        NSString *cap = [ns capitalizedString];
        replaceText(h, wasSel, std::string([cap UTF8String]));
    }
}

static void doSentenceCase() {
    NppHandle h = getCurScintilla();
    if (!h) return;
    bool wasSel;
    std::string text = getTextOrSelection(h, wasSel);
    if (text.empty()) return;
    @autoreleasepool {
        NSString *ns = [NSString stringWithUTF8String:text.c_str()];
        NSMutableString *result = [[ns lowercaseString] mutableCopy];
        bool newSentence = true;
        for (NSUInteger i = 0; i < result.length; i++) {
            unichar c = [result characterAtIndex:i];
            if (newSentence && [[NSCharacterSet letterCharacterSet] characterIsMember:c]) {
                NSString *upper = [[NSString stringWithCharacters:&c length:1] uppercaseString];
                [result replaceCharactersInRange:NSMakeRange(i, 1) withString:upper];
                newSentence = false;
            }
            if (c == '.' || c == '!' || c == '?') {
                newSentence = true;
            }
        }
        replaceText(h, wasSel, std::string([result UTF8String]));
    }
}

static void doInvertCase() {
    NppHandle h = getCurScintilla();
    if (!h) return;
    bool wasSel;
    std::string text = getTextOrSelection(h, wasSel);
    if (text.empty()) return;
    @autoreleasepool {
        NSMutableString *result = [NSMutableString stringWithUTF8String:text.c_str()];
        for (NSUInteger i = 0; i < result.length; i++) {
            unichar c = [result characterAtIndex:i];
            NSString *ch = [NSString stringWithCharacters:&c length:1];
            if ([ch isEqualToString:[ch uppercaseString]] && ![ch isEqualToString:[ch lowercaseString]]) {
                [result replaceCharactersInRange:NSMakeRange(i, 1) withString:[ch lowercaseString]];
            } else if ([ch isEqualToString:[ch lowercaseString]] && ![ch isEqualToString:[ch uppercaseString]]) {
                [result replaceCharactersInRange:NSMakeRange(i, 1) withString:[ch uppercaseString]];
            }
        }
        replaceText(h, wasSel, std::string([result UTF8String]));
    }
}

// ============================================================================
// HTML encoding / decoding
// ============================================================================

static void doEncodeHTML() {
    NppHandle h = getCurScintilla();
    if (!h) return;
    bool wasSel;
    std::string text = getTextOrSelection(h, wasSel);
    if (text.empty()) return;
    std::string result;
    result.reserve(text.size() * 2);
    for (char c : text) {
        switch (c) {
            case '&':  result += "&amp;"; break;
            case '<':  result += "&lt;"; break;
            case '>':  result += "&gt;"; break;
            case '"':  result += "&quot;"; break;
            default:   result += c; break;
        }
    }
    replaceText(h, wasSel, result);
}

static void doEncodeURIComponent() {
    NppHandle h = getCurScintilla();
    if (!h) return;
    bool wasSel;
    std::string text = getTextOrSelection(h, wasSel);
    if (text.empty()) return;
    std::ostringstream encoded;
    for (unsigned char c : text) {
        if (isalnum(c) || c == '-' || c == '_' || c == '.' || c == '~') {
            encoded << c;
        } else {
            encoded << '%' << std::uppercase << std::hex << std::setw(2) << std::setfill('0') << (int)c;
        }
    }
    replaceText(h, wasSel, encoded.str());
}

static void doDecodeURIComponent() {
    NppHandle h = getCurScintilla();
    if (!h) return;
    bool wasSel;
    std::string text = getTextOrSelection(h, wasSel);
    if (text.empty()) return;
    std::string result;
    for (size_t i = 0; i < text.size(); i++) {
        if (text[i] == '%' && i + 2 < text.size()) {
            int val = 0;
            if (sscanf(text.c_str() + i + 1, "%2x", &val) == 1) {
                result += (char)val;
                i += 2;
            } else {
                result += text[i];
            }
        } else if (text[i] == '+') {
            result += ' ';
        } else {
            result += text[i];
        }
    }
    replaceText(h, wasSel, result);
}

static void doStripHTMLTags(bool preserveTableTabs) {
    NppHandle h = getCurScintilla();
    if (!h) return;
    bool wasSel;
    std::string text = getTextOrSelection(h, wasSel);
    if (text.empty()) return;
    std::string result;
    result.reserve(text.size());
    bool inTag = false;
    std::string tagName;
    for (size_t i = 0; i < text.size(); i++) {
        if (text[i] == '<') {
            inTag = true;
            tagName.clear();
        } else if (text[i] == '>' && inTag) {
            inTag = false;
            // Convert table tags to tabs if requested
            if (preserveTableTabs) {
                std::string lower = tagName;
                for (auto &c : lower) c = tolower(c);
                if (lower == "td" || lower == "/td" || lower == "th" || lower == "/th") {
                    result += '\t';
                } else if (lower == "tr" || lower == "/tr" || lower == "br" || lower == "br/") {
                    result += '\n';
                }
            }
        } else if (inTag) {
            if (tagName.size() < 20 && !isspace(text[i])) {
                tagName += text[i];
            }
        } else {
            result += text[i];
        }
    }
    replaceText(h, wasSel, result);
}

// ============================================================================
// ROT13
// ============================================================================

static void doROT13() {
    NppHandle h = getCurScintilla();
    if (!h) return;
    bool wasSel;
    std::string text = getTextOrSelection(h, wasSel);
    if (text.empty()) return;
    for (auto &c : text) {
        if (c >= 'A' && c <= 'Z') c = 'A' + (c - 'A' + 13) % 26;
        else if (c >= 'a' && c <= 'z') c = 'a' + (c - 'a' + 13) % 26;
    }
    replaceText(h, wasSel, text);
}

// ============================================================================
// Number base conversions
// ============================================================================

static void doNumberConversion(int fromBase, int toBase) {
    NppHandle h = getCurScintilla();
    if (!h) return;
    bool wasSel;
    std::string text = getTextOrSelection(h, wasSel);
    if (text.empty()) return;
    auto lines = splitLines(text);
    std::string eol = getEolStr(h);
    for (auto &line : lines) {
        // Trim whitespace
        std::string trimmed = line;
        while (!trimmed.empty() && isspace(trimmed.front())) trimmed.erase(trimmed.begin());
        while (!trimmed.empty() && isspace(trimmed.back())) trimmed.pop_back();
        if (trimmed.empty()) continue;
        // Handle 0x prefix for hex
        std::string numStr = trimmed;
        if (fromBase == 16 && numStr.size() > 2 && numStr[0] == '0' && (numStr[1] == 'x' || numStr[1] == 'X')) {
            numStr = numStr.substr(2);
        }
        // Handle 0b prefix for binary
        if (fromBase == 2 && numStr.size() > 2 && numStr[0] == '0' && (numStr[1] == 'b' || numStr[1] == 'B')) {
            numStr = numStr.substr(2);
        }
        try {
            unsigned long long val = std::stoull(numStr, nullptr, fromBase);
            std::ostringstream oss;
            if (toBase == 16) {
                oss << std::hex << std::uppercase << val;
            } else if (toBase == 8) {
                oss << std::oct << val;
            } else if (toBase == 2) {
                if (val == 0) { oss << "0"; }
                else {
                    std::string bin;
                    unsigned long long v = val;
                    while (v) { bin = (char)('0' + (v & 1)) + bin; v >>= 1; }
                    oss << bin;
                }
            } else {
                oss << std::dec << val;
            }
            line = oss.str();
        } catch (...) {
            // leave line unchanged on parse error
        }
    }
    replaceText(h, wasSel, joinLines(lines, eol));
}

// C-style number: handles 0x (hex), 0 (octal), 0b (binary), or decimal
static void doCNumToDecimal() {
    NppHandle h = getCurScintilla();
    if (!h) return;
    bool wasSel;
    std::string text = getTextOrSelection(h, wasSel);
    if (text.empty()) return;
    auto lines = splitLines(text);
    std::string eol = getEolStr(h);
    for (auto &line : lines) {
        std::string trimmed = line;
        while (!trimmed.empty() && isspace(trimmed.front())) trimmed.erase(trimmed.begin());
        while (!trimmed.empty() && isspace(trimmed.back())) trimmed.pop_back();
        if (trimmed.empty()) continue;
        try {
            unsigned long long val = std::stoull(trimmed, nullptr, 0);
            line = std::to_string(val);
        } catch (...) {}
    }
    replaceText(h, wasSel, joinLines(lines, eol));
}

// ============================================================================
// Text to hex / hex to text
// ============================================================================

static void doTextToHex(int width) {
    NppHandle h = getCurScintilla();
    if (!h) return;
    bool wasSel;
    std::string text = getTextOrSelection(h, wasSel);
    if (text.empty()) return;
    std::string eol = getEolStr(h);
    std::ostringstream oss;
    int col = 0;
    for (size_t i = 0; i < text.size(); i++) {
        oss << std::hex << std::uppercase << std::setw(2) << std::setfill('0') << (int)(unsigned char)text[i];
        col += 2;
        if (i + 1 < text.size()) {
            if (col >= width) {
                oss << eol;
                col = 0;
            } else {
                oss << ' ';
                col++;
            }
        }
    }
    replaceText(h, wasSel, oss.str());
}

static void doHexToText() {
    NppHandle h = getCurScintilla();
    if (!h) return;
    bool wasSel;
    std::string text = getTextOrSelection(h, wasSel);
    if (text.empty()) return;
    std::string result;
    std::string hexBuf;
    for (char c : text) {
        if (isxdigit(c)) {
            hexBuf += c;
            if (hexBuf.size() == 2) {
                result += (char)strtol(hexBuf.c_str(), nullptr, 16);
                hexBuf.clear();
            }
        }
        // skip whitespace, commas, etc
    }
    replaceText(h, wasSel, result);
}

// ============================================================================
// Hex byte run conversions (little-endian)
// ============================================================================

static void doHexByteRunsToLittleEndian(int wordSize) {
    NppHandle h = getCurScintilla();
    if (!h) return;
    bool wasSel;
    std::string text = getTextOrSelection(h, wasSel);
    if (text.empty()) return;
    // Extract hex bytes
    std::vector<unsigned char> bytes;
    std::string hexBuf;
    for (char c : text) {
        if (isxdigit(c)) {
            hexBuf += c;
            if (hexBuf.size() == 2) {
                bytes.push_back((unsigned char)strtol(hexBuf.c_str(), nullptr, 16));
                hexBuf.clear();
            }
        }
    }
    // Reverse byte order within each word
    for (size_t i = 0; i + wordSize <= bytes.size(); i += wordSize) {
        std::reverse(bytes.begin() + i, bytes.begin() + i + wordSize);
    }
    // Output as hex
    std::ostringstream oss;
    for (size_t i = 0; i < bytes.size(); i++) {
        oss << std::hex << std::uppercase << std::setw(2) << std::setfill('0') << (int)bytes[i];
    }
    replaceText(h, wasSel, oss.str());
}

static void doLittleEndianToHexByteRuns() {
    // Same operation — reversing is its own inverse for same word size
    // Default to DWORD (4 bytes)
    doHexByteRunsToLittleEndian(4);
}

// ============================================================================
// Word count
// ============================================================================

static void doWordCount() {
    NppHandle h = getCurScintilla();
    if (!h) return;
    bool wasSel;
    std::string text = getTextOrSelection(h, wasSel);
    int words = 0, lines = 1, chars = (int)text.size();
    bool inWord = false;
    for (char c : text) {
        if (c == '\n') lines++;
        if (isspace(c)) {
            inWord = false;
        } else {
            if (!inWord) words++;
            inWord = true;
        }
    }
    std::ostringstream oss;
    oss << "Words: " << words << "\nLines: " << lines << "\nCharacters: " << chars;
    showAlert("Word Count", oss.str());
}

// ============================================================================
// Insert line numbers / delete first word
// ============================================================================

static void doInsertLineNumbers() {
    NppHandle h = getCurScintilla();
    if (!h) return;
    bool wasSel;
    std::string text = getTextOrSelection(h, wasSel);
    if (text.empty()) return;
    auto lines = splitLines(text);
    std::string eol = getEolStr(h);
    int digits = (int)std::to_string(lines.size()).size();
    for (size_t i = 0; i < lines.size(); i++) {
        std::ostringstream oss;
        oss << std::setw(digits) << std::setfill(' ') << (i + 1) << " " << lines[i];
        lines[i] = oss.str();
    }
    replaceText(h, wasSel, joinLines(lines, eol));
}

static void doDeleteFirstWord() {
    NppHandle h = getCurScintilla();
    if (!h) return;
    bool wasSel;
    std::string text = getTextOrSelection(h, wasSel);
    if (text.empty()) return;
    auto lines = splitLines(text);
    std::string eol = getEolStr(h);
    for (auto &line : lines) {
        size_t pos = 0;
        // Skip leading whitespace
        while (pos < line.size() && isspace(line[pos])) pos++;
        // Skip non-whitespace (the first word)
        while (pos < line.size() && !isspace(line[pos])) pos++;
        // Skip whitespace after the word
        while (pos < line.size() && isspace(line[pos])) pos++;
        if (pos < line.size()) {
            line = line.substr(pos);
        } else {
            line.clear();
        }
    }
    replaceText(h, wasSel, joinLines(lines, eol));
}

// ============================================================================
// Insert ruler
// ============================================================================

static void doInsertRuler() {
    NppHandle h = getCurScintilla();
    if (!h) return;
    std::string eol = getEolStr(h);
    std::string ruler;
    // Build a 120-column ruler
    for (int i = 0; i < 12; i++) {
        for (int j = 1; j <= 9; j++) ruler += std::to_string(j);
        ruler += '0';
    }
    std::string marks;
    for (int i = 0; i < 12; i++) {
        marks += "----+----|";
    }
    std::string result = ruler + eol + marks + eol;
    sci(h, SCI_REPLACESEL, 0, (intptr_t)result.c_str());
}

// ============================================================================
// Sort lines
// ============================================================================

static bool g_sortAscending = true;

static void doSortLines(bool caseSensitive) {
    NppHandle h = getCurScintilla();
    if (!h) return;
    bool wasSel;
    std::string text = getTextOrSelection(h, wasSel);
    if (text.empty()) return;
    auto lines = splitLines(text);
    std::string eol = getEolStr(h);
    if (caseSensitive) {
        std::sort(lines.begin(), lines.end());
    } else {
        std::sort(lines.begin(), lines.end(), [](const std::string &a, const std::string &b) {
            return strcasecmp(a.c_str(), b.c_str()) < 0;
        });
    }
    if (!g_sortAscending) {
        std::reverse(lines.begin(), lines.end());
    }
    replaceText(h, wasSel, joinLines(lines, eol));
}

// ============================================================================
// Unwrap / rewrap text
// ============================================================================

static void doUnwrapText() {
    NppHandle h = getCurScintilla();
    if (!h) return;
    bool wasSel;
    std::string text = getTextOrSelection(h, wasSel);
    if (text.empty()) return;
    std::string eol = getEolStr(h);
    // Merge non-blank lines into paragraphs. Double EOL starts new paragraph.
    auto lines = splitLines(text);
    std::string result;
    bool prevBlank = true;
    for (size_t i = 0; i < lines.size(); i++) {
        std::string trimmed = lines[i];
        while (!trimmed.empty() && isspace(trimmed.back())) trimmed.pop_back();
        if (trimmed.empty()) {
            if (!prevBlank) result += eol;
            result += eol;
            prevBlank = true;
        } else {
            if (!prevBlank) result += ' ';
            result += trimmed;
            prevBlank = false;
        }
    }
    replaceText(h, wasSel, result);
}

static void doRewrapText() {
    NppHandle h = getCurScintilla();
    if (!h) return;
    // Get wrap width from clipboard or default 72
    int wrapWidth = 72;
    std::string clip = getClipboardText();
    if (!clip.empty()) {
        try {
            int w = std::stoi(clip);
            if (w > 0 && w < 10000) wrapWidth = w;
        } catch (...) {}
    }
    bool wasSel;
    std::string text = getTextOrSelection(h, wasSel);
    if (text.empty()) return;
    std::string eol = getEolStr(h);
    auto lines = splitLines(text);
    std::string result;
    for (size_t i = 0; i < lines.size(); i++) {
        std::string &line = lines[i];
        if ((int)line.size() <= wrapWidth) {
            if (i > 0) result += eol;
            result += line;
        } else {
            int col = 0;
            size_t lastSpace = 0;
            if (i > 0) result += eol;
            for (size_t j = 0; j < line.size(); j++) {
                if (line[j] == ' ') lastSpace = result.size();
                result += line[j];
                col++;
                if (col >= wrapWidth && lastSpace > 0) {
                    result[lastSpace] = '\n';
                    if (eol == "\r\n") result.insert(lastSpace, "\r");
                    else if (eol == "\r") result[lastSpace] = '\r';
                    col = (int)(result.size() - lastSpace - eol.size());
                    lastSpace = 0;
                }
            }
        }
    }
    replaceText(h, wasSel, result);
}

// ============================================================================
// Line up by character
// ============================================================================

static void doLineUp(char alignChar) {
    NppHandle h = getCurScintilla();
    if (!h) return;
    bool wasSel;
    std::string text = getTextOrSelection(h, wasSel);
    if (text.empty()) return;
    auto lines = splitLines(text);
    std::string eol = getEolStr(h);
    if (lines.size() < 2) return;
    // Find the max position of the align character across all lines
    size_t maxPos = 0;
    std::vector<size_t> positions;
    for (const auto &line : lines) {
        size_t pos = line.find(alignChar);
        positions.push_back(pos);
        if (pos != std::string::npos && pos > maxPos) maxPos = pos;
    }
    // Pad each line so the align character lines up
    for (size_t i = 0; i < lines.size(); i++) {
        if (positions[i] != std::string::npos && positions[i] < maxPos) {
            std::string padding(maxPos - positions[i], ' ');
            lines[i].insert(positions[i], padding);
        }
    }
    replaceText(h, wasSel, joinLines(lines, eol));
}

// ============================================================================
// Trim trailing space / delete blank lines
// ============================================================================

static void doTrimTrailingSpace() {
    NppHandle h = getCurScintilla();
    if (!h) return;
    bool wasSel;
    std::string text = getTextOrSelection(h, wasSel);
    if (text.empty()) return;
    auto lines = splitLines(text);
    std::string eol = getEolStr(h);
    for (auto &line : lines) {
        while (!line.empty() && (line.back() == ' ' || line.back() == '\t')) {
            line.pop_back();
        }
    }
    replaceText(h, wasSel, joinLines(lines, eol));
}

static void doDeleteBlankLines() {
    NppHandle h = getCurScintilla();
    if (!h) return;
    bool wasSel;
    std::string text = getTextOrSelection(h, wasSel);
    if (text.empty()) return;
    auto lines = splitLines(text);
    std::string eol = getEolStr(h);
    std::vector<std::string> result;
    for (const auto &line : lines) {
        bool blank = true;
        for (char c : line) {
            if (!isspace(c)) { blank = false; break; }
        }
        if (!blank) result.push_back(line);
    }
    replaceText(h, wasSel, joinLines(result, eol));
}

static void doDeleteSurplusBlankLines() {
    NppHandle h = getCurScintilla();
    if (!h) return;
    bool wasSel;
    std::string text = getTextOrSelection(h, wasSel);
    if (text.empty()) return;
    auto lines = splitLines(text);
    std::string eol = getEolStr(h);
    std::vector<std::string> result;
    bool prevBlank = false;
    for (const auto &line : lines) {
        bool blank = true;
        for (char c : line) {
            if (!isspace(c)) { blank = false; break; }
        }
        if (blank && prevBlank) continue;
        result.push_back(line);
        prevBlank = blank;
    }
    replaceText(h, wasSel, joinLines(result, eol));
}

// ============================================================================
// Reindent C++ code
// ============================================================================

static void doReindentCode() {
    NppHandle h = getCurScintilla();
    if (!h) return;
    bool wasSel;
    std::string text = getTextOrSelection(h, wasSel);
    if (text.empty()) return;
    bool useTabs = (bool)sci(h, SCI_GETUSETABS, 0, 0);
    int tabWidth = (int)sci(h, SCI_GETTABWIDTH, 0, 0);
    if (tabWidth < 1) tabWidth = 4;
    auto lines = splitLines(text);
    std::string eol = getEolStr(h);
    int indent = 0;
    for (auto &line : lines) {
        // Trim leading whitespace
        size_t firstNonSpace = 0;
        while (firstNonSpace < line.size() && (line[firstNonSpace] == ' ' || line[firstNonSpace] == '\t')) {
            firstNonSpace++;
        }
        std::string content = line.substr(firstNonSpace);
        // Check for closing brace at start of line
        if (!content.empty() && (content[0] == '}' || content[0] == ')' || content[0] == ']')) {
            indent--;
            if (indent < 0) indent = 0;
        }
        // Build indentation
        std::string indentStr;
        if (useTabs) {
            indentStr = std::string(indent, '\t');
        } else {
            indentStr = std::string(indent * tabWidth, ' ');
        }
        line = indentStr + content;
        // Count braces to adjust indent for next line
        for (char c : content) {
            if (c == '{' || c == '(' || c == '[') indent++;
            else if (c == '}' || c == ')' || c == ']') indent--;
        }
        if (indent < 0) indent = 0;
    }
    replaceText(h, wasSel, joinLines(lines, eol));
}

// ============================================================================
// Space to tabs / tabs to spaces
// ============================================================================

static void doSpace2Tabs() {
    NppHandle h = getCurScintilla();
    if (!h) return;
    int tabWidth = (int)sci(h, SCI_GETTABWIDTH, 0, 0);
    if (tabWidth < 1) tabWidth = 4;
    bool wasSel;
    std::string text = getTextOrSelection(h, wasSel);
    if (text.empty()) return;
    auto lines = splitLines(text);
    std::string eol = getEolStr(h);
    bool useTabs = (bool)sci(h, SCI_GETUSETABS, 0, 0);
    for (auto &line : lines) {
        if (useTabs) {
            // Convert leading spaces to tabs
            size_t spaces = 0;
            while (spaces < line.size() && line[spaces] == ' ') spaces++;
            if (spaces > 0) {
                int tabs = (int)(spaces / tabWidth);
                int rem = (int)(spaces % tabWidth);
                line = std::string(tabs, '\t') + std::string(rem, ' ') + line.substr(spaces);
            }
        } else {
            // Convert leading tabs to spaces
            size_t tabs = 0;
            while (tabs < line.size() && line[tabs] == '\t') tabs++;
            if (tabs > 0) {
                line = std::string(tabs * tabWidth, ' ') + line.substr(tabs);
            }
        }
    }
    replaceText(h, wasSel, joinLines(lines, eol));
}

// ============================================================================
// Indent operations
// ============================================================================

static void doIndentLines() {
    NppHandle h = getCurScintilla();
    if (!h) return;
    bool wasSel;
    std::string text = getTextOrSelection(h, wasSel);
    if (text.empty()) return;
    bool useTabs = (bool)sci(h, SCI_GETUSETABS, 0, 0);
    int tabWidth = (int)sci(h, SCI_GETTABWIDTH, 0, 0);
    auto lines = splitLines(text);
    std::string eol = getEolStr(h);
    // Find minimum indentation
    int minIndent = INT_MAX;
    for (const auto &line : lines) {
        if (line.empty()) continue;
        int ind = 0;
        for (char c : line) {
            if (c == ' ') ind++;
            else if (c == '\t') ind += tabWidth;
            else break;
        }
        if (ind < minIndent) minIndent = ind;
    }
    if (minIndent == INT_MAX) minIndent = 0;
    // Remove minimum indentation from all lines (sticky left margin)
    for (auto &line : lines) {
        int removed = 0;
        size_t pos = 0;
        while (pos < line.size() && removed < minIndent) {
            if (line[pos] == ' ') { removed++; pos++; }
            else if (line[pos] == '\t') { removed += tabWidth; pos++; }
            else break;
        }
        line = line.substr(pos);
    }
    replaceText(h, wasSel, joinLines(lines, eol));
}

static void doIndentLinesSurround() {
    NppHandle h = getCurScintilla();
    if (!h) return;
    bool wasSel;
    std::string text = getTextOrSelection(h, wasSel);
    if (text.empty()) return;
    bool useTabs = (bool)sci(h, SCI_GETUSETABS, 0, 0);
    int tabWidth = (int)sci(h, SCI_GETTABWIDTH, 0, 0);
    std::string eol = getEolStr(h);
    std::string indStr = useTabs ? "\t" : std::string(tabWidth, ' ');
    auto lines = splitLines(text);
    std::string result = "{" + eol;
    for (auto &line : lines) {
        result += indStr + line + eol;
    }
    result += "}";
    replaceText(h, wasSel, result);
}

// ============================================================================
// Pre/Post-pend lines (convert text to code)
// ============================================================================

static void doPrePostPendLines() {
    NppHandle h = getCurScintilla();
    if (!h) return;
    bool wasSel;
    std::string text = getTextOrSelection(h, wasSel);
    if (text.empty()) return;
    auto lines = splitLines(text);
    std::string eol = getEolStr(h);
    for (auto &line : lines) {
        // Escape backslashes and quotes
        std::string escaped;
        for (char c : line) {
            if (c == '\\') escaped += "\\\\";
            else if (c == '"') escaped += "\\\"";
            else escaped += c;
        }
        line = "command(\"" + escaped + "\");";
    }
    replaceText(h, wasSel, joinLines(lines, eol));
}

// ============================================================================
// Add up numbers
// ============================================================================

static void doAddUp() {
    NppHandle h = getCurScintilla();
    if (!h) return;
    bool wasSel;
    std::string text = getTextOrSelection(h, wasSel);
    if (text.empty()) return;
    auto lines = splitLines(text);
    double sum = 0;
    int count = 0;
    for (const auto &line : lines) {
        std::string trimmed = line;
        while (!trimmed.empty() && isspace(trimmed.front())) trimmed.erase(trimmed.begin());
        while (!trimmed.empty() && isspace(trimmed.back())) trimmed.pop_back();
        if (trimmed.empty()) continue;
        try {
            sum += std::stod(trimmed);
            count++;
        } catch (...) {
            // Extract numbers with regex
            std::regex re("-?\\d+\\.?\\d*");
            std::sregex_iterator it(trimmed.begin(), trimmed.end(), re), end;
            for (; it != end; ++it) {
                try { sum += std::stod(it->str()); count++; } catch (...) {}
            }
        }
    }
    std::ostringstream oss;
    oss << "Sum: " << sum << "\nCount: " << count;
    if (count > 0) oss << "\nAverage: " << (sum / count);
    showAlert("Add Up Numbers", oss.str());
}

// ============================================================================
// Base64
// ============================================================================

static void doBase64Decode() {
    NppHandle h = getCurScintilla();
    if (!h) return;
    bool wasSel;
    std::string text = getTextOrSelection(h, wasSel);
    if (text.empty()) return;
    @autoreleasepool {
        // Strip whitespace
        std::string clean;
        for (char c : text) if (!isspace(c)) clean += c;
        NSData *data = [[NSData alloc] initWithBase64EncodedString:
            [NSString stringWithUTF8String:clean.c_str()] options:0];
        if (data && data.length > 0) {
            std::string decoded((const char *)data.bytes, data.length);
            replaceText(h, wasSel, decoded);
        } else {
            showAlert("Base64 Decode", "Invalid Base64 input.");
        }
    }
}

static void doBase64Encode() {
    NppHandle h = getCurScintilla();
    if (!h) return;
    bool wasSel;
    std::string text = getTextOrSelection(h, wasSel);
    if (text.empty()) return;
    @autoreleasepool {
        NSData *data = [NSData dataWithBytes:text.data() length:text.size()];
        NSString *encoded = [data base64EncodedStringWithOptions:0];
        if (encoded) {
            replaceText(h, wasSel, std::string([encoded UTF8String]));
        }
    }
}

// ============================================================================
// EBCDIC conversion
// ============================================================================

static const unsigned char ASCII_TO_EBCDIC[256] = {
    0x00,0x01,0x02,0x03,0x37,0x2D,0x2E,0x2F,0x16,0x05,0x25,0x0B,0x0C,0x0D,0x0E,0x0F,
    0x10,0x11,0x12,0x13,0x3C,0x3D,0x32,0x26,0x18,0x19,0x3F,0x27,0x1C,0x1D,0x1E,0x1F,
    0x40,0x5A,0x7F,0x7B,0x5B,0x6C,0x50,0x7D,0x4D,0x5D,0x5C,0x4E,0x6B,0x60,0x4B,0x61,
    0xF0,0xF1,0xF2,0xF3,0xF4,0xF5,0xF6,0xF7,0xF8,0xF9,0x7A,0x5E,0x4C,0x7E,0x6E,0x6F,
    0x7C,0xC1,0xC2,0xC3,0xC4,0xC5,0xC6,0xC7,0xC8,0xC9,0xD1,0xD2,0xD3,0xD4,0xD5,0xD6,
    0xD7,0xD8,0xD9,0xE2,0xE3,0xE4,0xE5,0xE6,0xE7,0xE8,0xE9,0xAD,0xE0,0xBD,0x5F,0x6D,
    0x79,0x81,0x82,0x83,0x84,0x85,0x86,0x87,0x88,0x89,0x91,0x92,0x93,0x94,0x95,0x96,
    0x97,0x98,0x99,0xA2,0xA3,0xA4,0xA5,0xA6,0xA7,0xA8,0xA9,0xC0,0x4F,0xD0,0xA1,0x07,
    0x20,0x21,0x22,0x23,0x24,0x15,0x06,0x17,0x28,0x29,0x2A,0x2B,0x2C,0x09,0x0A,0x1B,
    0x30,0x31,0x1A,0x33,0x34,0x35,0x36,0x08,0x38,0x39,0x3A,0x3B,0x04,0x14,0x3E,0xFF,
    0x41,0xAA,0x4A,0xB1,0x9F,0xB2,0x6A,0xB5,0xBB,0xB4,0x9A,0x8A,0xB0,0xCA,0xAF,0xBC,
    0x90,0x8F,0xEA,0xFA,0xBE,0xA0,0xB6,0xB3,0x9D,0xDA,0x9B,0x8B,0xB7,0xB8,0xB9,0xAB,
    0x64,0x65,0x62,0x66,0x63,0x67,0x9E,0x68,0x74,0x71,0x72,0x73,0x78,0x75,0x76,0x77,
    0xAC,0x69,0xED,0xEE,0xEB,0xEF,0xEC,0xBF,0x80,0xFD,0xFE,0xFB,0xFC,0xBA,0xAE,0x59,
    0x44,0x45,0x42,0x46,0x43,0x47,0x9C,0x48,0x54,0x51,0x52,0x53,0x58,0x55,0x56,0x57,
    0x8C,0x49,0xCD,0xCE,0xCB,0xCF,0xCC,0xE1,0x70,0xDD,0xDE,0xDB,0xDC,0x8D,0x8E,0xDF
};

static const unsigned char EBCDIC_TO_ASCII[256] = {
    0x00,0x01,0x02,0x03,0x9C,0x09,0x86,0x7F,0x97,0x8D,0x8E,0x0B,0x0C,0x0D,0x0E,0x0F,
    0x10,0x11,0x12,0x13,0x9D,0x85,0x08,0x87,0x18,0x19,0x92,0x8F,0x1C,0x1D,0x1E,0x1F,
    0x80,0x81,0x82,0x83,0x84,0x0A,0x17,0x1B,0x88,0x89,0x8A,0x8B,0x8C,0x05,0x06,0x07,
    0x90,0x91,0x16,0x93,0x94,0x95,0x96,0x04,0x98,0x99,0x9A,0x9B,0x14,0x15,0x9E,0x1A,
    0x20,0xA0,0xE2,0xE4,0xE0,0xE1,0xE3,0xE5,0xE7,0xF1,0xA2,0x2E,0x3C,0x28,0x2B,0x7C,
    0x26,0xE9,0xEA,0xEB,0xE8,0xED,0xEE,0xEF,0xEC,0xDF,0x21,0x24,0x2A,0x29,0x3B,0x5E,
    0x2D,0x2F,0xC2,0xC4,0xC0,0xC1,0xC3,0xC5,0xC7,0xD1,0xA6,0x2C,0x25,0x5F,0x3E,0x3F,
    0xF8,0xC9,0xCA,0xCB,0xC8,0xCD,0xCE,0xCF,0xCC,0x60,0x3A,0x23,0x40,0x27,0x3D,0x22,
    0xD8,0x61,0x62,0x63,0x64,0x65,0x66,0x67,0x68,0x69,0xAB,0xBB,0xF0,0xFD,0xFE,0xB1,
    0xB0,0x6A,0x6B,0x6C,0x6D,0x6E,0x6F,0x70,0x71,0x72,0xAA,0xBA,0xE6,0xB8,0xC6,0xA4,
    0xB5,0x7E,0x73,0x74,0x75,0x76,0x77,0x78,0x79,0x7A,0xA1,0xBF,0xD0,0x5B,0xDE,0xAE,
    0xAC,0xA3,0xA5,0xB7,0xA9,0xA7,0xB6,0xBC,0xBD,0xBE,0xDD,0xA8,0xAF,0x5D,0xB4,0xD7,
    0x7B,0x41,0x42,0x43,0x44,0x45,0x46,0x47,0x48,0x49,0xAD,0xF4,0xF6,0xF2,0xF3,0xF5,
    0x7D,0x4A,0x4B,0x4C,0x4D,0x4E,0x4F,0x50,0x51,0x52,0xB9,0xFB,0xFC,0xF9,0xFA,0xFF,
    0x5C,0xF7,0x53,0x54,0x55,0x56,0x57,0x58,0x59,0x5A,0xB2,0xD4,0xD6,0xD2,0xD3,0xD5,
    0x30,0x31,0x32,0x33,0x34,0x35,0x36,0x37,0x38,0x39,0xB3,0xDB,0xDC,0xD9,0xDA,0x9F
};

static void doASCIItoEBCDIC() {
    NppHandle h = getCurScintilla();
    if (!h) return;
    bool wasSel;
    std::string text = getTextOrSelection(h, wasSel);
    for (auto &c : text) c = (char)ASCII_TO_EBCDIC[(unsigned char)c];
    replaceText(h, wasSel, text);
}

static void doEBCDICtoASCII() {
    NppHandle h = getCurScintilla();
    if (!h) return;
    bool wasSel;
    std::string text = getTextOrSelection(h, wasSel);
    for (auto &c : text) c = (char)EBCDIC_TO_ASCII[(unsigned char)c];
    replaceText(h, wasSel, text);
}

// ============================================================================
// Date/time insertion
// ============================================================================

static void doInsertDateTime(bool longFormat) {
    NppHandle h = getCurScintilla();
    if (!h) return;
    @autoreleasepool {
        NSDateFormatter *fmt = [[NSDateFormatter alloc] init];
        fmt.dateStyle = longFormat ? NSDateFormatterLongStyle : NSDateFormatterShortStyle;
        fmt.timeStyle = NSDateFormatterShortStyle;
        NSString *str = [fmt stringFromDate:[NSDate date]];
        sci(h, SCI_REPLACESEL, 0, (intptr_t)[str UTF8String]);
    }
}

// ============================================================================
// Empty undo buffer
// ============================================================================

static void doEmptyUndoBuffer() {
    NppHandle h = getCurScintilla();
    if (!h) return;
    sci(h, SCI_EMPTYUNDOBUFFER, 0, 0);
}

// ============================================================================
// Zap characters
// ============================================================================

static void doZapSpace() {
    NppHandle h = getCurScintilla();
    if (!h) return;
    bool wasSel;
    std::string text = getTextOrSelection(h, wasSel);
    if (text.empty()) return;
    for (auto &c : text) {
        if (c != '\r' && c != '\n' && c != '\t') c = ' ';
    }
    replaceText(h, wasSel, text);
}

static void doZapNonPrint() {
    NppHandle h = getCurScintilla();
    if (!h) return;
    bool wasSel;
    std::string text = getTextOrSelection(h, wasSel);
    if (text.empty()) return;
    for (auto &c : text) {
        unsigned char uc = (unsigned char)c;
        if (uc < 32 && uc != '\r' && uc != '\n' && uc != '\t') c = '#';
        else if (uc == 127) c = '#';
    }
    replaceText(h, wasSel, text);
}

// ============================================================================
// Split lines at character
// ============================================================================

static void doSplitLinesAt(char style) {
    NppHandle h = getCurScintilla();
    if (!h) return;
    // Get split character from clipboard, default to comma
    std::string clip = getClipboardText();
    char splitChar = ',';
    if (clip.size() == 1) splitChar = clip[0];

    bool wasSel;
    std::string text = getTextOrSelection(h, wasSel);
    if (text.empty()) return;
    std::string eol = getEolStr(h);
    std::string result;
    bool inString = false;
    char stringDelim = (style == 'v') ? '\'' : '"'; // VB uses ', C uses "
    for (size_t i = 0; i < text.size(); i++) {
        if (text[i] == stringDelim) {
            inString = !inString;
            result += text[i];
        } else if (!inString && text[i] == splitChar) {
            result += text[i];
            result += eol;
        } else {
            result += text[i];
        }
    }
    replaceText(h, wasSel, result);
}

// ============================================================================
// Duplicate line or block
// ============================================================================

static void doDuplicateLineOrBlock() {
    NppHandle h = getCurScintilla();
    if (!h) return;
    intptr_t selLen = sci(h, SCI_GETSELTEXT, 0, 0);
    if (selLen > 1) {
        std::string sel(selLen, '\0');
        sci(h, SCI_GETSELTEXT, 0, (intptr_t)sel.data());
        sel.resize(strlen(sel.c_str()));
        intptr_t selEnd = sci(h, SCI_GETSELECTIONEND, 0, 0);
        sci(h, SCI_GOTOPOS, selEnd, 0);
        sci(h, SCI_ADDTEXT, sel.size(), (intptr_t)sel.c_str());
        sci(h, SCI_SETSEL, selEnd, selEnd + sel.size());
    } else {
        sci(h, SCI_LINEDUPLICATE, 0, 0);
    }
}

// ============================================================================
// Mark Word Find
// ============================================================================

static bool g_markWordCaseSensitive = false;
static bool g_markWordWholeWord = false;

static void doMarkWordFind(int dir) {
    NppHandle h = getCurScintilla();
    if (!h) return;
    intptr_t curPos = sci(h, SCI_GETCURRENTPOS, 0, 0);
    intptr_t selLen = sci(h, SCI_GETSELTEXT, 0, 0);
    if (selLen <= 1) {
        // Select current word
        intptr_t wordStart = sci(h, SCI_WORDSTARTPOSITION, curPos, 1);
        intptr_t wordEnd = sci(h, SCI_WORDENDPOSITION, curPos, 1);
        if (wordStart != wordEnd) {
            sci(h, SCI_SETSEL, dir < 0 ? wordEnd : wordStart, dir < 0 ? wordStart : wordEnd);
        }
    } else {
        // Search for selected text
        std::string sel(selLen, '\0');
        sci(h, SCI_GETSELTEXT, 0, (intptr_t)sel.data());
        sel.resize(strlen(sel.c_str()));
        intptr_t p1 = sci(h, SCI_GETSELECTIONSTART, 0, 0);
        intptr_t p2 = sci(h, SCI_GETSELECTIONEND, 0, 0);
        // Set up TextToFindFull
        Sci_TextToFindFull ttf;
        memset(&ttf, 0, sizeof(ttf));
        ttf.lpstrText = sel.c_str();
        if (dir < 0) {
            ttf.chrg.cpMin = p1;
            ttf.chrg.cpMax = 0;
        } else {
            ttf.chrg.cpMin = p2;
            ttf.chrg.cpMax = sci(h, SCI_GETLENGTH, 0, 0);
        }
        int flags = 0;
        if (g_markWordCaseSensitive) flags |= SCFIND_MATCHCASE;
        if (g_markWordWholeWord) flags |= SCFIND_WHOLEWORD;
        intptr_t found = sci(h, SCI_FINDTEXTFULL, flags, (intptr_t)&ttf);
        if (found >= 0) {
            sci(h, SCI_SETSEL,
                dir < 0 ? ttf.chrgText.cpMax : ttf.chrgText.cpMin,
                dir < 0 ? ttf.chrgText.cpMin : ttf.chrgText.cpMax);
        }
    }
}

// ============================================================================
// About
// ============================================================================

static void doAbout() {
    showAlert("About TextFX",
        "TextFX, a Plugin for Notepad++ by Chris Severance,\n"
        "performs a variety of common conversions on selected text.\n"
        "Adapted to Notepad++ v8+ by Karlheinz Graf.\n"
        "macOS port: 2026.");
}

// ============================================================================
// Menu command wrappers
// ============================================================================

static void pfconvert1q2q()         { doSimpleReplace("'", "\""); }
static void pfconvert2q1q()         { doSimpleReplace("\"", "'"); }
static void pfconvertqtswap()       { doCharSwap("\"'", "'\""); }
static void pfconvertqtdrop()       { doCharDrop("\"'"); }
static void pfconvertescapesq()     { doSimpleReplace("\"", "\\\""); }
static void pfconvertescape1qs1q()  { doSimpleReplace("'", "\\'"); }
static void pfconvertescape1qsq()   { doSimpleReplace("'", "\\\""); }
static void pfconvertescapeboth()   { NppHandle h = getCurScintilla(); if (!h) return; bool ws; std::string t = getTextOrSelection(h, ws); t = replaceAllOccurrences(t, "'", "\\'"); t = replaceAllOccurrences(t, "\"", "\\\""); replaceText(h, ws, t); }
static void pfconvertunescapesq()   { doSimpleReplace("\\\"", "\""); }
static void pfconvertunescapes1q1q(){ doSimpleReplace("\\'", "'"); }
static void pfconvertunescapesq1q() { doSimpleReplace("\\\"", "'"); }
static void pfconvertunescapeboth() { NppHandle h = getCurScintilla(); if (!h) return; bool ws; std::string t = getTextOrSelection(h, ws); t = replaceAllOccurrences(t, "\\'", "'"); t = replaceAllOccurrences(t, "\\\"", "\""); replaceText(h, ws, t); }
static void pfconvertescape2q22q()  { doSimpleReplace("\"", "\"\""); }
static void pfconvertescape1q22q()  { doSimpleReplace("'", "\"\""); }
static void pfconvertunescape22q2q(){ doSimpleReplace("\"\"", "\""); }
static void pfconvertunescape22q1q(){ doSimpleReplace("\"\"", "'"); }
static void pfconvertuppercase()    { doUpperCase(); }
static void pfconvertlowercase()    { doLowerCase(); }
static void pfconvertpropercase()   { doProperCase(); }
static void pfconvertsentencecase() { doSentenceCase(); }
static void pfconvertinvertcase()   { doInvertCase(); }
static void pfzapspace()           { doZapSpace(); }
static void pfzapnonprint()        { doZapNonPrint(); }
static void pfencodeHTML()         { doEncodeHTML(); }
static void pfencodeURIcomponent() { doEncodeURIComponent(); }
static void pfdecodeURIcomponent() { doDecodeURIComponent(); }
static void pfstripHTMLtags()      { doStripHTMLTags(true); }
static void pfstripHTMLnotabs()    { doStripHTMLTags(false); }
static void pfrot13()              { doROT13(); }
static void pfconvertdecimal2binary() { doNumberConversion(10, 2); }
static void pfconvertdecimal2octal()  { doNumberConversion(10, 8); }
static void pfconvertdecimal2hex()    { doNumberConversion(10, 16); }
static void pfconverthex2decimal()    { doNumberConversion(16, 10); }
static void pfconvertoctal2decimal()  { doNumberConversion(8, 10); }
static void pfconvertbinary2decimal() { doNumberConversion(2, 10); }
static void pfconvertcnum2decimal()   { doCNumToDecimal(); }
static void pftohex16()            { doTextToHex(16); }
static void pftohex32()            { doTextToHex(32); }
static void pftohex64()            { doTextToHex(64); }
static void pftohex128()           { doTextToHex(128); }
static void pffromhex()            { doHexToText(); }
static void pfhexbyterunstolittlendian2() { doHexByteRunsToLittleEndian(2); }
static void pfhexbyterunstolittlendian4() { doHexByteRunsToLittleEndian(4); }
static void pflittlendiantohexbyteruns()  { doLittleEndianToHexByteRuns(); }
static void pfwordcount()          { doWordCount(); }
static void pfinsertlinenumbers()  { doInsertLineNumbers(); }
static void pfdeletefirstword()    { doDeleteFirstWord(); }
static void pfinsertruler()        { doInsertRuler(); }
static void pfqsortlinesc()       { doSortLines(true); }
static void pfqsortlinesnc()      { doSortLines(false); }
static void pfunwraptext()         { doUnwrapText(); }
static void pfrewraptext()         { doRewrapText(); }
static void pflineupcomma()        { doLineUp(','); }
static void pflineupequals()       { doLineUp('='); }
static void pflineupclipboard()    { std::string clip = getClipboardText(); if (clip.size() == 1) doLineUp(clip[0]); }
static void pftrimtrailingspace()  { doTrimTrailingSpace(); }
static void pfdeleteblanklines()   { doDeleteBlankLines(); }
static void pfdeleteblanklines2()  { doDeleteSurplusBlankLines(); }
static void pfreindentcode()       { doReindentCode(); }
static void pfspace2tabs()         { doSpace2Tabs(); }
static void pfindentlines()        { doIndentLines(); }
static void pfindentlinessurround(){ doIndentLinesSurround(); }
static void pfprepostpendlines()   { doPrePostPendLines(); }
static void pfaddup()              { doAddUp(); }
static void pfbase64decode()       { doBase64Decode(); }
static void pfbase64encode()       { doBase64Encode(); }
static void pfascii2EBCDIC()       { doASCIItoEBCDIC(); }
static void pfEBCDIC2ascii()       { doEBCDICtoASCII(); }
static void pfinsertShortDateTime() { doInsertDateTime(false); }
static void pfinsertLongDateTime()  { doInsertDateTime(true); }
static void pfemptyundobuffer()    { doEmptyUndoBuffer(); }
static void pfsplitlinesatchvb()   { doSplitLinesAt('v'); }
static void pfsplitlinesatchc()    { doSplitLinesAt('c'); }
static void pfDuplicateLineOrBlock() { doDuplicateLineOrBlock(); }
static void pfMarkWordFindReverse() { doMarkWordFind(-1); }
static void pfMarkWordFindForward() { doMarkWordFind(1); }
static void pfabout()              { doAbout(); }

// ============================================================================
// ============================================================================
//  Phase 2+ port — features beyond the original macOS port baseline.
//  No host changes required: everything below uses standard Scintilla
//  messages, Cocoa APIs, and NSUserDefaults persistence under the plugin's
//  own suite name.
// ============================================================================
// ============================================================================

static NSString *const kTextFXPrefsSuite = @"org.notepad-plus-plus.NPPTextFX";

static NSUserDefaults *textFXPrefs() {
    static NSUserDefaults *prefs = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        prefs = [[NSUserDefaults alloc] initWithSuiteName:kTextFXPrefsSuite];
    });
    return prefs;
}

static bool prefBool(NSString *key, bool defaultValue) {
    NSUserDefaults *p = textFXPrefs();
    if (![p objectForKey:key]) return defaultValue;
    return [p boolForKey:key];
}
static void setPrefBool(NSString *key, bool value) { [textFXPrefs() setBool:value forKey:key]; }

// NPP message: NPPM_SETMENUITEMCHECK — toggle the checkmark on a plugin menu
// item by cmdID. Used for sort/mark-word/viz-setting toggles.
static void setMenuCheck(int cmdID, bool checked) {
    nppData._sendMessage(nppData._nppHandle, NPPM_SETMENUITEMCHECK, (uintptr_t)cmdID, checked ? 1 : 0);
}

// ============================================================================
// Toggle state — persistent flags backed by NSUserDefaults
// ============================================================================

static NSString *const kPrefSortAscending = @"sort.ascending";       // default YES
static NSString *const kPrefSortUnique    = @"sort.unique";          // default NO
static NSString *const kPrefMarkCase      = @"markword.matchCase";   // default NO
static NSString *const kPrefMarkWhole     = @"markword.wholeWord";   // default NO
static NSString *const kPrefVizCase       = @"viz.matchCase";        // default NO
static NSString *const kPrefVizWhole      = @"viz.wholeWord";        // default NO
static NSString *const kPrefVizRegex      = @"viz.regex";            // default NO

// g_sortAscending, g_markWordCaseSensitive, g_markWordWholeWord are declared
// earlier in this file (existing port baseline). The new toggle commands
// below mutate those existing globals so the existing doSortLines /
// doMarkWordFind helpers pick up the modified state.
static bool g_sortUnique    = false;
static bool g_vizCase       = false;
static bool g_vizWhole      = false;
static bool g_vizRegex      = false;

static int g_cmdIdSortAsc        = -1;
static int g_cmdIdSortUnique     = -1;
static int g_cmdIdMarkCase       = -1;
static int g_cmdIdMarkWhole      = -1;
static int g_cmdIdVizCase        = -1;
static int g_cmdIdVizWhole       = -1;
static int g_cmdIdVizRegex       = -1;

static void loadToggleState() {
    g_sortAscending          = prefBool(kPrefSortAscending, true);
    g_sortUnique             = prefBool(kPrefSortUnique,    false);
    g_markWordCaseSensitive  = prefBool(kPrefMarkCase,      false);
    g_markWordWholeWord      = prefBool(kPrefMarkWhole,     false);
    g_vizCase                = prefBool(kPrefVizCase,       false);
    g_vizWhole      = prefBool(kPrefVizWhole,      false);
    g_vizRegex      = prefBool(kPrefVizRegex,      false);
}

static void syncToggleChecks() {
    if (g_cmdIdSortAsc    >= 0) setMenuCheck(g_cmdIdSortAsc,    g_sortAscending);
    if (g_cmdIdSortUnique >= 0) setMenuCheck(g_cmdIdSortUnique, g_sortUnique);
    if (g_cmdIdMarkCase   >= 0) setMenuCheck(g_cmdIdMarkCase,   g_markWordCaseSensitive);
    if (g_cmdIdMarkWhole  >= 0) setMenuCheck(g_cmdIdMarkWhole,  g_markWordWholeWord);
    if (g_cmdIdVizCase    >= 0) setMenuCheck(g_cmdIdVizCase,    g_vizCase);
    if (g_cmdIdVizWhole   >= 0) setMenuCheck(g_cmdIdVizWhole,   g_vizWhole);
    if (g_cmdIdVizRegex   >= 0) setMenuCheck(g_cmdIdVizRegex,   g_vizRegex);
}

static void pfSortAscending()           { g_sortAscending = !g_sortAscending; setPrefBool(kPrefSortAscending, g_sortAscending); setMenuCheck(g_cmdIdSortAsc, g_sortAscending); }
static void pfSortLinesUnique()         { g_sortUnique = !g_sortUnique;       setPrefBool(kPrefSortUnique,    g_sortUnique);    setMenuCheck(g_cmdIdSortUnique, g_sortUnique); }
static void pfMarkWordFindCaseSensitive(){ g_markWordCaseSensitive = !g_markWordCaseSensitive; setPrefBool(kPrefMarkCase,  g_markWordCaseSensitive); setMenuCheck(g_cmdIdMarkCase,  g_markWordCaseSensitive); }
static void pfMarkWordFindWholeWord()   { g_markWordWholeWord     = !g_markWordWholeWord;     setPrefBool(kPrefMarkWhole, g_markWordWholeWord);     setMenuCheck(g_cmdIdMarkWhole, g_markWordWholeWord); }
static void pfVizCaseSensitive()        { g_vizCase = !g_vizCase;             setPrefBool(kPrefVizCase,       g_vizCase);       setMenuCheck(g_cmdIdVizCase, g_vizCase); }
static void pfVizWholeWords()           { g_vizWhole = !g_vizWhole;           setPrefBool(kPrefVizWhole,      g_vizWhole);      setMenuCheck(g_cmdIdVizWhole, g_vizWhole); }
static void pfVizRegex()                { g_vizRegex = !g_vizRegex;           setPrefBool(kPrefVizRegex,      g_vizRegex);      setMenuCheck(g_cmdIdVizRegex, g_vizRegex); }

// ============================================================================
// Brace matching — uses Scintilla SCI_BRACEMATCH
// ============================================================================

// Returns the matching brace pos for the brace at curPos, or INVALID_POSITION (-1).
static intptr_t findBraceMatch(NppHandle h, intptr_t curPos) {
    if (curPos < 0) return -1;
    intptr_t docLen = sci(h, SCI_GETLENGTH);
    if (docLen <= 0) return -1;

    auto charAt = [&](intptr_t p) -> char {
        if (p < 0 || p >= docLen) return 0;
        return (char)sci(h, SCI_GETCHARAT, (uintptr_t)p);
    };
    auto isBrace = [](char c) {
        return c=='('||c==')'||c=='['||c==']'||c=='{'||c=='}'||c=='<'||c=='>';
    };

    // Allow the caret to be just before OR just after a brace — Scintilla's
    // BRACEMATCH only matches when the position is exactly on the brace.
    intptr_t pos = curPos;
    if (!isBrace(charAt(pos)) && pos > 0 && isBrace(charAt(pos - 1))) pos--;
    if (!isBrace(charAt(pos))) return -1;

    intptr_t match = sci(h, SCI_BRACEMATCH, (uintptr_t)pos, 0);
    return match;
}

static void pffindmatchchar() {
    NppHandle h = getCurScintilla(); if (!h) return;
    intptr_t pos = sci(h, SCI_GETCURRENTPOS);
    intptr_t m = findBraceMatch(h, pos);
    if (m < 0) { NSBeep(); return; }
    sci(h, SCI_GOTOPOS, (uintptr_t)m);
}

static void pfmarkmatchchar() {
    NppHandle h = getCurScintilla(); if (!h) return;
    intptr_t pos = sci(h, SCI_GETCURRENTPOS);
    intptr_t m = findBraceMatch(h, pos);
    if (m < 0) { NSBeep(); return; }
    intptr_t a = std::min(pos, m);
    intptr_t b = std::max(pos, m) + 1;
    sci(h, SCI_SETSEL, (uintptr_t)a, (intptr_t)b);
}

static void pfdeletebracepair() {
    NppHandle h = getCurScintilla(); if (!h) return;
    intptr_t pos = sci(h, SCI_GETCURRENTPOS);
    intptr_t m = findBraceMatch(h, pos);
    if (m < 0) { NSBeep(); return; }
    intptr_t a = std::min(pos, m);
    intptr_t b = std::max(pos, m);
    sci(h, SCI_BEGINUNDOACTION);
    sci(h, SCI_DELETERANGE, (uintptr_t)b, 1);
    sci(h, SCI_DELETERANGE, (uintptr_t)a, 1);
    sci(h, SCI_ENDUNDOACTION);
}

static void pfmarkmatchline() {
    NppHandle h = getCurScintilla(); if (!h) return;
    intptr_t pos = sci(h, SCI_GETCURRENTPOS);
    intptr_t m = findBraceMatch(h, pos);
    if (m < 0) { NSBeep(); return; }
    intptr_t lineA = sci(h, SCI_LINEFROMPOSITION, (uintptr_t)std::min(pos, m));
    intptr_t lineB = sci(h, SCI_LINEFROMPOSITION, (uintptr_t)std::max(pos, m));
    intptr_t a = sci(h, SCI_POSITIONFROMLINE, (uintptr_t)lineA);
    intptr_t b = sci(h, SCI_POSITIONFROMLINE, (uintptr_t)(lineB + 1));
    sci(h, SCI_SETSEL, (uintptr_t)a, b);
}

// ============================================================================
// Insert ASCII Chart or Character
// ============================================================================

static void doInsertAsciiChart() {
    @autoreleasepool {
        NSPanel *panel = [[NSPanel alloc]
            initWithContentRect:NSMakeRect(0, 0, 520, 360)
                      styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                                | NSWindowStyleMaskResizable | NSWindowStyleMaskUtilityWindow
                        backing:NSBackingStoreBuffered defer:NO];
        panel.title = @"ASCII Chart — click a character to insert";
        [panel center];

        NSView *content = panel.contentView;
        NSScrollView *sv = [[NSScrollView alloc] initWithFrame:NSMakeRect(8, 40, 504, 312)];
        sv.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
        sv.hasVerticalScroller = YES;
        sv.borderType = NSBezelBorder;

        // Grid: 16 cols × 8 rows for 0..127. Each cell = button.
        NSView *grid = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 496, 8 * 36)];
        const char *ctrlNames[] = {
            "NUL","SOH","STX","ETX","EOT","ENQ","ACK","BEL","BS","HT","LF","VT","FF","CR","SO","SI",
            "DLE","DC1","DC2","DC3","DC4","NAK","SYN","ETB","CAN","EM","SUB","ESC","FS","GS","RS","US"
        };
        for (int code = 0; code < 128; code++) {
            int col = code % 16, row = code / 16;
            NSRect r = NSMakeRect(col * 31, (7 - row) * 36, 30, 34);
            NSButton *b = [[NSButton alloc] initWithFrame:r];
            b.bezelStyle = NSBezelStyleShadowlessSquare;
            b.tag = code;
            NSString *label;
            if (code < 32)         label = [NSString stringWithFormat:@"%3d\n%s", code, ctrlNames[code]];
            else if (code == 127)  label = @"127\nDEL";
            else                   label = [NSString stringWithFormat:@"%3d\n%c", code, code];
            b.title = label;
            b.font = [NSFont systemFontOfSize:9];
            b.target = NSApp;
            b.action = @selector(stopModalWithCode:);
            [grid addSubview:b];
        }
        sv.documentView = grid;
        [content addSubview:sv];

        NSButton *cancel = [[NSButton alloc] initWithFrame:NSMakeRect(424, 8, 80, 24)];
        cancel.title = @"Cancel";
        cancel.bezelStyle = NSBezelStyleRounded;
        cancel.target = NSApp;
        cancel.action = @selector(stopModal);
        cancel.keyEquivalent = @"\e";
        [content addSubview:cancel];

        NSModalResponse rc = [NSApp runModalForWindow:panel];
        [panel close];
        if (rc <= 0 || rc >= 128) return;
        // rc is the ASCII code; insert the character.
        NppHandle h = getCurScintilla(); if (!h) return;
        char chBuf[2] = { (char)rc, 0 };
        sci(h, SCI_REPLACESEL, 0, (intptr_t)chBuf);
    }
}
static void pfinsertasciichart() { doInsertAsciiChart(); }

// ============================================================================
// UUdecode
// ============================================================================

static std::string uuDecodeBlock(const std::string &line) {
    if (line.empty()) return "";
    int n = ((unsigned char)line[0] - 32) & 077;
    if (n <= 0) return "";
    std::string out;
    out.reserve(n);
    size_t pos = 1;
    while ((int)out.size() < n && pos + 3 < line.size()) {
        int a = ((unsigned char)line[pos+0] - 32) & 077;
        int b = ((unsigned char)line[pos+1] - 32) & 077;
        int c = ((unsigned char)line[pos+2] - 32) & 077;
        int d = ((unsigned char)line[pos+3] - 32) & 077;
        pos += 4;
        if ((int)out.size() < n) out.push_back((char)((a << 2) | (b >> 4)));
        if ((int)out.size() < n) out.push_back((char)(((b & 0xF) << 4) | (c >> 2)));
        if ((int)out.size() < n) out.push_back((char)(((c & 0x3) << 6) | d));
    }
    return out;
}

static void doUUdecode() {
    NppHandle h = getCurScintilla(); if (!h) return;
    bool ws; std::string in = getTextOrSelection(h, ws);
    if (in.empty()) return;
    std::vector<std::string> lines = splitLines(in);
    std::string out;
    bool inBlock = false;
    for (const auto &raw : lines) {
        if (!inBlock) {
            if (raw.compare(0, 6, "begin ") == 0) inBlock = true;
            continue;
        }
        if (raw == "end" || raw.empty()) { inBlock = false; continue; }
        if (raw == "`") continue;  // legal "end of data" sentinel
        out += uuDecodeBlock(raw);
    }
    replaceText(h, ws, out);
}
static void pfuudecode() { doUUdecode(); }

// ============================================================================
// KOI8_R ↔ CP1251 — Russian encoding conversions (single-byte → single-byte)
// ============================================================================

// CP1251 byte (0x80–0xFF) → Unicode codepoint
static const uint16_t cp1251_table[128] = {
    0x0402,0x0403,0x201A,0x0453,0x201E,0x2026,0x2020,0x2021,0x20AC,0x2030,0x0409,0x2039,0x040A,0x040C,0x040B,0x040F,
    0x0452,0x2018,0x2019,0x201C,0x201D,0x2022,0x2013,0x2014,0x0000,0x2122,0x0459,0x203A,0x045A,0x045C,0x045B,0x045F,
    0x00A0,0x040E,0x045E,0x0408,0x00A4,0x0490,0x00A6,0x00A7,0x0401,0x00A9,0x0404,0x00AB,0x00AC,0x00AD,0x00AE,0x0407,
    0x00B0,0x00B1,0x0406,0x0456,0x0491,0x00B5,0x00B6,0x00B7,0x0451,0x2116,0x0454,0x00BB,0x0458,0x0405,0x0455,0x0457,
    0x0410,0x0411,0x0412,0x0413,0x0414,0x0415,0x0416,0x0417,0x0418,0x0419,0x041A,0x041B,0x041C,0x041D,0x041E,0x041F,
    0x0420,0x0421,0x0422,0x0423,0x0424,0x0425,0x0426,0x0427,0x0428,0x0429,0x042A,0x042B,0x042C,0x042D,0x042E,0x042F,
    0x0430,0x0431,0x0432,0x0433,0x0434,0x0435,0x0436,0x0437,0x0438,0x0439,0x043A,0x043B,0x043C,0x043D,0x043E,0x043F,
    0x0440,0x0441,0x0442,0x0443,0x0444,0x0445,0x0446,0x0447,0x0448,0x0449,0x044A,0x044B,0x044C,0x044D,0x044E,0x044F
};

// KOI8-R byte (0x80–0xFF) → Unicode codepoint
static const uint16_t koi8r_table[128] = {
    0x2500,0x2502,0x250C,0x2510,0x2514,0x2518,0x251C,0x2524,0x252C,0x2534,0x253C,0x2580,0x2584,0x2588,0x258C,0x2590,
    0x2591,0x2592,0x2593,0x2320,0x25A0,0x2219,0x221A,0x2248,0x2264,0x2265,0x00A0,0x2321,0x00B0,0x00B2,0x00B7,0x00F7,
    0x2550,0x2551,0x2552,0x0451,0x2553,0x2554,0x2555,0x2556,0x2557,0x2558,0x2559,0x255A,0x255B,0x255C,0x255D,0x255E,
    0x255F,0x2560,0x2561,0x0401,0x2562,0x2563,0x2564,0x2565,0x2566,0x2567,0x2568,0x2569,0x256A,0x256B,0x256C,0x00A9,
    0x044E,0x0430,0x0431,0x0446,0x0434,0x0435,0x0444,0x0433,0x0445,0x0438,0x0439,0x043A,0x043B,0x043C,0x043D,0x043E,
    0x043F,0x044F,0x0440,0x0441,0x0442,0x0443,0x0436,0x0432,0x044C,0x044B,0x0437,0x0448,0x044D,0x0449,0x0447,0x044A,
    0x042E,0x0410,0x0411,0x0426,0x0414,0x0415,0x0424,0x0413,0x0425,0x0418,0x0419,0x041A,0x041B,0x041C,0x041D,0x041E,
    0x041F,0x042F,0x0420,0x0421,0x0422,0x0423,0x0416,0x0412,0x042C,0x042B,0x0417,0x0428,0x042D,0x0429,0x0427,0x042A
};

static std::string appendUtf8(uint16_t cp) {
    std::string s;
    if (cp == 0) return s;
    if (cp < 0x80) s.push_back((char)cp);
    else if (cp < 0x800) {
        s.push_back((char)(0xC0 | (cp >> 6)));
        s.push_back((char)(0x80 | (cp & 0x3F)));
    } else {
        s.push_back((char)(0xE0 | (cp >> 12)));
        s.push_back((char)(0x80 | ((cp >> 6) & 0x3F)));
        s.push_back((char)(0x80 | (cp & 0x3F)));
    }
    return s;
}

// Decode a single-byte chunk (input ANSI bytes 0–255) via mapping → UTF-8.
static std::string singleByteToUtf8(const std::string &in, const uint16_t *table) {
    std::string out;
    out.reserve(in.size() * 2);
    for (unsigned char b : in) {
        if (b < 0x80) out.push_back((char)b);
        else out.append(appendUtf8(table[b - 0x80]));
    }
    return out;
}

// Encode UTF-8 → single-byte using a reverse lookup of the table (best effort).
static std::string utf8ToSingleByte(const std::string &in, const uint16_t *table) {
    std::map<uint16_t, unsigned char> rev;
    for (int i = 0; i < 128; i++) if (table[i]) rev[table[i]] = (unsigned char)(0x80 + i);
    std::string out;
    size_t i = 0;
    while (i < in.size()) {
        unsigned char c = in[i];
        if (c < 0x80) { out.push_back((char)c); i++; continue; }
        uint16_t cp = 0;
        int n;
        if      ((c & 0xE0) == 0xC0) { cp = c & 0x1F; n = 2; }
        else if ((c & 0xF0) == 0xE0) { cp = c & 0x0F; n = 3; }
        else                         { i++; continue; }
        if (i + (size_t)n > in.size()) break;
        for (int k = 1; k < n; k++) cp = (cp << 6) | (in[i+k] & 0x3F);
        i += n;
        auto it = rev.find(cp);
        out.push_back(it != rev.end() ? (char)it->second : '?');
    }
    return out;
}

static void pfKOI8_Rtocp1251() {
    NppHandle h = getCurScintilla(); if (!h) return;
    bool ws; std::string in = getTextOrSelection(h, ws);
    // Treat input as raw single-byte (KOI8) → roundtrip via UTF-8 → CP1251 bytes.
    std::string utf8 = singleByteToUtf8(in, koi8r_table);
    std::string out  = utf8ToSingleByte(utf8, cp1251_table);
    replaceText(h, ws, out);
}
static void pfcp1251toKOI8_R() {
    NppHandle h = getCurScintilla(); if (!h) return;
    bool ws; std::string in = getTextOrSelection(h, ws);
    std::string utf8 = singleByteToUtf8(in, cp1251_table);
    std::string out  = utf8ToSingleByte(utf8, koi8r_table);
    replaceText(h, ws, out);
}

// ============================================================================
// Column / Block editing
// ============================================================================

// Fill Down — pad lines so the selected rectangle's first row's column-range
// text gets repeated down through the selected rows. "Insert" mode inserts;
// "Overwrite" mode overwrites.
static void doFillDown(bool overwrite) {
    NppHandle h = getCurScintilla(); if (!h) return;
    intptr_t startSel = sci(h, SCI_GETSELECTIONSTART);
    intptr_t endSel   = sci(h, SCI_GETSELECTIONEND);
    if (startSel == endSel) { NSBeep(); return; }

    intptr_t startLine = sci(h, SCI_LINEFROMPOSITION, (uintptr_t)startSel);
    intptr_t endLine   = sci(h, SCI_LINEFROMPOSITION, (uintptr_t)endSel);
    if (endLine == startLine) { NSBeep(); return; }

    intptr_t startCol = sci(h, SCI_GETCOLUMN, (uintptr_t)startSel);
    intptr_t endCol   = sci(h, SCI_GETCOLUMN, (uintptr_t)endSel);
    if (endCol < startCol) std::swap(startCol, endCol);

    // First-row text (the pattern to fill).
    intptr_t firstStart = sci(h, SCI_FINDCOLUMN, (uintptr_t)startLine, (intptr_t)startCol);
    intptr_t firstEnd   = sci(h, SCI_FINDCOLUMN, (uintptr_t)startLine, (intptr_t)endCol);
    intptr_t len = firstEnd - firstStart;
    if (len <= 0) { NSBeep(); return; }
    // Read the cell's bytes one at a time. Avoids depending on
    // Sci_TextRange / SCI_GETTEXTRANGE (not exposed in the host's
    // public Scintilla.h on macOS).
    std::string pattern(len, 0);
    for (intptr_t k = 0; k < len; k++)
        pattern[k] = (char)sci(h, SCI_GETCHARAT, (uintptr_t)(firstStart + k));

    sci(h, SCI_BEGINUNDOACTION);
    for (intptr_t ln = startLine + 1; ln <= endLine; ln++) {
        intptr_t insertAt = sci(h, SCI_FINDCOLUMN, (uintptr_t)ln, (intptr_t)startCol);
        intptr_t lineEnd  = sci(h, SCI_GETLINEENDPOSITION, (uintptr_t)ln);
        if (overwrite) {
            intptr_t overEnd = sci(h, SCI_FINDCOLUMN, (uintptr_t)ln, (intptr_t)endCol);
            if (overEnd > lineEnd) overEnd = lineEnd;
            sci(h, SCI_SETTARGETRANGE, (uintptr_t)insertAt, (intptr_t)overEnd);
            sci(h, SCI_REPLACETARGET, (uintptr_t)pattern.size(), (intptr_t)pattern.c_str());
        } else {
            sci(h, SCI_INSERTTEXT, (uintptr_t)insertAt, (intptr_t)pattern.c_str());
        }
    }
    sci(h, SCI_ENDUNDOACTION);
}
static void pffilldownins()  { doFillDown(false); }
static void pffilldownover() { doFillDown(true); }

// Insert (Clipboard) through lines — paste clipboard text once at the start of
// each line in the current selection, at the selection's starting column.
static void doInsertClipboardColumn() {
    NppHandle h = getCurScintilla(); if (!h) return;
    std::string clip = getClipboardText();
    if (clip.empty()) { NSBeep(); return; }
    intptr_t startSel = sci(h, SCI_GETSELECTIONSTART);
    intptr_t endSel   = sci(h, SCI_GETSELECTIONEND);
    intptr_t startLine = sci(h, SCI_LINEFROMPOSITION, (uintptr_t)startSel);
    intptr_t endLine   = sci(h, SCI_LINEFROMPOSITION, (uintptr_t)endSel);
    intptr_t startCol  = sci(h, SCI_GETCOLUMN, (uintptr_t)startSel);

    sci(h, SCI_BEGINUNDOACTION);
    for (intptr_t ln = endLine; ln >= startLine; ln--) {
        intptr_t insertAt = sci(h, SCI_FINDCOLUMN, (uintptr_t)ln, (intptr_t)startCol);
        sci(h, SCI_INSERTTEXT, (uintptr_t)insertAt, (intptr_t)clip.c_str());
    }
    sci(h, SCI_ENDUNDOACTION);
}
static void pfinsertclipboardcolumn() { doInsertClipboardColumn(); }

// ============================================================================
// Quoted-string strip/kill (VB " only / C " and ')
// ============================================================================

// dialect: 'v' = VB (only " quotes, "" is escape inside)
//          'c' = C  (" and ' both, \\" / \\' as escapes)
// mode: 'strip' = keep only quoted runs, separate by clip-char (or newline)
//       'kill'  = remove whitespace OUTSIDE quotes, keep everything else
static std::string processQuoted(const std::string &in, char dialect, char mode, char sep) {
    std::string out;
    out.reserve(in.size());
    bool inSq = false, inDq = false;
    std::string current;
    auto flushStrip = [&]() {
        if (!current.empty()) {
            if (!out.empty()) out.push_back(sep);
            out += current;
            current.clear();
        }
    };
    for (size_t i = 0; i < in.size(); i++) {
        char c = in[i];
        if (inDq) {
            if (c == '"') {
                if (dialect == 'v' && i + 1 < in.size() && in[i+1] == '"') {
                    if (mode == 'k') out.append("\"\"");
                    else current.append("\"\"");
                    i++;
                } else {
                    inDq = false;
                    if (mode == 'k') out.push_back('"');
                    else current.push_back('"'), flushStrip();
                }
            } else if (dialect == 'c' && c == '\\' && i + 1 < in.size()) {
                if (mode == 'k') { out.push_back(c); out.push_back(in[i+1]); }
                else { current.push_back(c); current.push_back(in[i+1]); }
                i++;
            } else {
                if (mode == 'k') out.push_back(c);
                else current.push_back(c);
            }
        } else if (inSq) {
            if (c == '\'') {
                inSq = false;
                if (mode == 'k') out.push_back('\'');
                else current.push_back('\''), flushStrip();
            } else if (c == '\\' && i + 1 < in.size()) {
                if (mode == 'k') { out.push_back(c); out.push_back(in[i+1]); }
                else { current.push_back(c); current.push_back(in[i+1]); }
                i++;
            } else {
                if (mode == 'k') out.push_back(c);
                else current.push_back(c);
            }
        } else {
            if (c == '"') {
                inDq = true;
                if (mode == 'k') out.push_back('"');
                else current.push_back('"');
            } else if (dialect == 'c' && c == '\'') {
                inSq = true;
                if (mode == 'k') out.push_back('\'');
                else current.push_back('\'');
            } else {
                // Outside any quote.
                if (mode == 'k') {
                    if (!isspace((unsigned char)c)) out.push_back(c);
                }
                // strip mode drops everything outside quotes
            }
        }
    }
    if (mode == 's') flushStrip();
    return out;
}

static char clipFirstCharOrDefault(char fallback) {
    std::string clip = getClipboardText();
    if (clip.empty() || clip.size() > 20) return fallback;
    return clip[0];
}

static void pffindqtstringvb()    { NppHandle h = getCurScintilla(); if (!h) return; bool ws; std::string t = getTextOrSelection(h, ws); replaceText(h, ws, processQuoted(t, 'v', 's', clipFirstCharOrDefault('\n'))); }
static void pffindqtstringc()     { NppHandle h = getCurScintilla(); if (!h) return; bool ws; std::string t = getTextOrSelection(h, ws); replaceText(h, ws, processQuoted(t, 'c', 's', clipFirstCharOrDefault('\n'))); }
static void pfkillwhitenonqtvb()  { NppHandle h = getCurScintilla(); if (!h) return; bool ws; std::string t = getTextOrSelection(h, ws); replaceText(h, ws, processQuoted(t, 'v', 'k', 0)); }
static void pfkillwhitenonqtc()   { NppHandle h = getCurScintilla(); if (!h) return; bool ws; std::string t = getTextOrSelection(h, ws); replaceText(h, ws, processQuoted(t, 'c', 'k', 0)); }

// ============================================================================
// Visibility (V:) — show/hide lines, sequences, viz copy/cut/paste
// ============================================================================

static void hideLineRange(NppHandle h, intptr_t a, intptr_t b) {
    if (a > b) std::swap(a, b);
    sci(h, SCI_HIDELINES, (uintptr_t)a, b);
}
static void showLineRange(NppHandle h, intptr_t a, intptr_t b) {
    if (a > b) std::swap(a, b);
    sci(h, SCI_SHOWLINES, (uintptr_t)a, b);
}

// "Show selected" → make all lines NOT in selection invisible (show only
// those between start/end selection). If selection is empty, show ALL.
static void doVizShow(bool inverse) {
    NppHandle h = getCurScintilla(); if (!h) return;
    intptr_t totalLines = sci(h, SCI_GETLINECOUNT);
    intptr_t startSel = sci(h, SCI_GETSELECTIONSTART);
    intptr_t endSel   = sci(h, SCI_GETSELECTIONEND);
    if (startSel == endSel) {
        // No selection — show or hide ALL
        if (!inverse) showLineRange(h, 0, totalLines - 1);
        else          hideLineRange(h, 0, totalLines - 1);
        return;
    }
    intptr_t selA = sci(h, SCI_LINEFROMPOSITION, (uintptr_t)startSel);
    intptr_t selB = sci(h, SCI_LINEFROMPOSITION, (uintptr_t)endSel);
    if (!inverse) {
        // Show selection lines, hide the rest.
        showLineRange(h, selA, selB);
        if (selA > 0)               hideLineRange(h, 0, selA - 1);
        if (selB < totalLines - 1)  hideLineRange(h, selB + 1, totalLines - 1);
    } else {
        // Hide selection lines, show the rest.
        hideLineRange(h, selA, selB);
        if (selA > 0)               showLineRange(h, 0, selA - 1);
        if (selB < totalLines - 1)  showLineRange(h, selB + 1, totalLines - 1);
    }
}
static void doVizInvert() {
    NppHandle h = getCurScintilla(); if (!h) return;
    intptr_t totalLines = sci(h, SCI_GETLINECOUNT);
    sci(h, SCI_BEGINUNDOACTION);
    for (intptr_t i = 0; i < totalLines; i++) {
        bool vis = sci(h, SCI_GETLINEVISIBLE, (uintptr_t)i) != 0;
        if (vis) sci(h, SCI_HIDELINES, (uintptr_t)i, i);
        else     sci(h, SCI_SHOWLINES, (uintptr_t)i, i);
    }
    sci(h, SCI_ENDUNDOACTION);
}

static std::string getLineText(NppHandle h, intptr_t lineNo) {
    intptr_t lineLen = sci(h, SCI_LINELENGTH, (uintptr_t)lineNo);
    if (lineLen <= 0) return "";
    std::string buf(lineLen + 1, 0);
    sci(h, SCI_GETLINE, (uintptr_t)lineNo, (intptr_t)buf.data());
    buf.resize(strnlen(buf.data(), lineLen + 1));
    // Trim trailing newline so contains-checks aren't fooled by EOL.
    while (!buf.empty() && (buf.back() == '\n' || buf.back() == '\r')) buf.pop_back();
    return buf;
}

static bool lineMatchesClip(const std::string &line, const std::string &needle) {
    if (needle.empty()) return false;
    if (g_vizCase) {
        if (g_vizWhole) {
            // Crude whole-word match: needle bounded by non-alnum or string edge.
            for (size_t p = 0; (p = line.find(needle, p)) != std::string::npos; p++) {
                bool lOK = (p == 0) || !isalnum((unsigned char)line[p-1]);
                bool rOK = (p + needle.size() == line.size())
                        || !isalnum((unsigned char)line[p + needle.size()]);
                if (lOK && rOK) return true;
            }
            return false;
        }
        return line.find(needle) != std::string::npos;
    } else {
        // Case-insensitive (ASCII fold).
        std::string h2 = line, n2 = needle;
        std::transform(h2.begin(), h2.end(), h2.begin(), ::tolower);
        std::transform(n2.begin(), n2.end(), n2.begin(), ::tolower);
        if (g_vizWhole) {
            for (size_t p = 0; (p = h2.find(n2, p)) != std::string::npos; p++) {
                bool lOK = (p == 0) || !isalnum((unsigned char)h2[p-1]);
                bool rOK = (p + n2.size() == h2.size()) || !isalnum((unsigned char)h2[p + n2.size()]);
                if (lOK && rOK) return true;
            }
            return false;
        }
        return h2.find(n2) != std::string::npos;
    }
}

// hideIfContains: true → hide lines containing clip text. false → hide lines NOT containing.
static void doVizClipLines(bool hide, bool whenContains) {
    NppHandle h = getCurScintilla(); if (!h) return;
    std::string needle = getClipboardText();
    if (needle.empty()) { showAlert("TextFX", "Clipboard is empty."); return; }
    intptr_t totalLines = sci(h, SCI_GETLINECOUNT);
    sci(h, SCI_BEGINUNDOACTION);
    for (intptr_t i = 0; i < totalLines; i++) {
        std::string ln = getLineText(h, i);
        bool match = lineMatchesClip(ln, needle);
        bool act = whenContains ? match : !match;
        if (act) {
            if (hide) sci(h, SCI_HIDELINES, (uintptr_t)i, i);
            else      sci(h, SCI_SHOWLINES, (uintptr_t)i, i);
        }
    }
    sci(h, SCI_ENDUNDOACTION);
}

static void doVizShowMoreLines() {
    NppHandle h = getCurScintilla(); if (!h) return;
    intptr_t curLine = sci(h, SCI_LINEFROMPOSITION, (uintptr_t)sci(h, SCI_GETCURRENTPOS));
    intptr_t totalLines = sci(h, SCI_GETLINECOUNT);
    intptr_t lo = std::max((intptr_t)0, curLine - 5);
    intptr_t hi = std::min(totalLines - 1, curLine + 5);
    showLineRange(h, lo, hi);
}

static void pfvizshowselectedalllines()   { doVizShow(false); }
static void pfvizhideselectedalllines()   { doVizShow(true); }
static void pfvizinvertselectedalllines() { doVizInvert(); }
static void pfvizhidecliplines()          { doVizClipLines(true,  true);  }
static void pfvizhideclipclines()         { doVizClipLines(true,  false); }
static void pfvizshowcliplines()          { doVizClipLines(false, true);  }
static void pfvizshowclipclines()         { doVizClipLines(false, false); }
static void pfvizshowmorelines()          { doVizShowMoreLines(); }

// Viz copy/cut/delete — operate on visible-only or invisible-only portion of selection.
static std::string collectSelectionFiltered(NppHandle h, bool wantVisible) {
    intptr_t startSel = sci(h, SCI_GETSELECTIONSTART);
    intptr_t endSel   = sci(h, SCI_GETSELECTIONEND);
    if (startSel == endSel) return "";
    intptr_t startLine = sci(h, SCI_LINEFROMPOSITION, (uintptr_t)startSel);
    intptr_t endLine   = sci(h, SCI_LINEFROMPOSITION, (uintptr_t)endSel);
    std::string out;
    std::string eol = getEolStr(h);
    for (intptr_t ln = startLine; ln <= endLine; ln++) {
        bool vis = sci(h, SCI_GETLINEVISIBLE, (uintptr_t)ln) != 0;
        if (vis != wantVisible) continue;
        if (!out.empty()) out += eol;
        out += getLineText(h, ln);
    }
    return out;
}

static void setClipboardText(const std::string &s) {
    @autoreleasepool {
        NSPasteboard *pb = [NSPasteboard generalPasteboard];
        [pb clearContents];
        [pb setString:[NSString stringWithUTF8String:s.c_str()] forType:NSPasteboardTypeString];
    }
}

static void pfvizcopyvisible()    { NppHandle h = getCurScintilla(); if (!h) return; setClipboardText(collectSelectionFiltered(h, true)); }
static void pfvizcopyinvisible()  { NppHandle h = getCurScintilla(); if (!h) return; setClipboardText(collectSelectionFiltered(h, false)); }

static void doVizDelete(bool wantVisible) {
    NppHandle h = getCurScintilla(); if (!h) return;
    intptr_t startSel = sci(h, SCI_GETSELECTIONSTART);
    intptr_t endSel   = sci(h, SCI_GETSELECTIONEND);
    if (startSel == endSel) return;
    intptr_t startLine = sci(h, SCI_LINEFROMPOSITION, (uintptr_t)startSel);
    intptr_t endLine   = sci(h, SCI_LINEFROMPOSITION, (uintptr_t)endSel);
    sci(h, SCI_BEGINUNDOACTION);
    // Walk lines from bottom to top so positions don't shift.
    for (intptr_t ln = endLine; ln >= startLine; ln--) {
        bool vis = sci(h, SCI_GETLINEVISIBLE, (uintptr_t)ln) != 0;
        if (vis != wantVisible) continue;
        intptr_t a = sci(h, SCI_POSITIONFROMLINE, (uintptr_t)ln);
        intptr_t b = sci(h, SCI_POSITIONFROMLINE, (uintptr_t)(ln + 1));
        sci(h, SCI_DELETERANGE, (uintptr_t)a, (intptr_t)(b - a));
    }
    sci(h, SCI_ENDUNDOACTION);
}

static void pfvizcutvisible()     { NppHandle h = getCurScintilla(); if (!h) return; setClipboardText(collectSelectionFiltered(h, true));  doVizDelete(true); }
static void pfvizcutinvisible()   { NppHandle h = getCurScintilla(); if (!h) return; setClipboardText(collectSelectionFiltered(h, false)); doVizDelete(false); }
static void pfvizdeletevisible()  { doVizDelete(true); }
static void pfvizdeleteinvisible(){ doVizDelete(false); }

// ============================================================================
// Find/Replace dialog — Phase 1 (centerpiece)
//
// Cocoa-native NSPanel. Two NSTextView fields (multi-line, paste-with-newlines
// works), 11 search options, up/down direction, find/replace history dropdowns
// backed by NSUserDefaults, regex preset menu, Find/Count/Replace&FindAgain/
// ReplaceRest/RestorePos buttons. No host changes — talks to the active
// Scintilla view via standard SCI_SEARCHNEXT / target-replace messages.
// ============================================================================

static NSString *const kPrefFindHistory      = @"findReplace.findHistory";
static NSString *const kPrefReplaceHistory   = @"findReplace.replaceHistory";
static NSString *const kPrefFR_MatchCase     = @"findReplace.matchCase";
static NSString *const kPrefFR_WholeWord     = @"findReplace.wholeWord";
static NSString *const kPrefFR_StartWord     = @"findReplace.startWord";
static NSString *const kPrefFR_Regex         = @"findReplace.regex";
static NSString *const kPrefFR_Incremental   = @"findReplace.incremental";
static NSString *const kPrefFR_Selection     = @"findReplace.selection";
static NSString *const kPrefFR_Wrap          = @"findReplace.wrap";
static NSString *const kPrefFR_RecurseRepl   = @"findReplace.recurseRepl";
static NSString *const kPrefFR_OnePerLine    = @"findReplace.onePerLine";
static NSString *const kPrefFR_VisibleOnly   = @"findReplace.visibleOnly";
static NSString *const kPrefFR_ReplMatchCase = @"findReplace.replMatchCase";
static NSString *const kPrefFR_DirectionUp   = @"findReplace.directionUp";
static NSString *const kPrefFR_Autograb      = @"findReplace.autograb";

#define MAX_FR_HISTORY 25

@interface TextFXFindReplaceWindowController : NSWindowController <NSTextViewDelegate>
@property (nonatomic, strong) NSTextView *findView;
@property (nonatomic, strong) NSTextView *replaceView;
@property (nonatomic, strong) NSPopUpButton *findHistory;
@property (nonatomic, strong) NSPopUpButton *replaceHistory;
@property (nonatomic, strong) NSPopUpButton *regexPresets;
@property (nonatomic, strong) NSButton *chkAutograb;
@property (nonatomic, strong) NSButton *chkMatchCase;
@property (nonatomic, strong) NSButton *chkWholeWord;
@property (nonatomic, strong) NSButton *chkStartWord;
@property (nonatomic, strong) NSButton *chkRegex;
@property (nonatomic, strong) NSButton *chkIncremental;
@property (nonatomic, strong) NSButton *chkSelection;
@property (nonatomic, strong) NSButton *chkWrap;
@property (nonatomic, strong) NSButton *chkRecurseRepl;
@property (nonatomic, strong) NSButton *chkOnePerLine;
@property (nonatomic, strong) NSButton *chkVisibleOnly;
@property (nonatomic, strong) NSButton *chkReplMatchCase;
@property (nonatomic, strong) NSButton *radUp;
@property (nonatomic, strong) NSButton *radDown;
@property (nonatomic, strong) NSTextField *fldColumns;
@property (nonatomic, strong) NSTextField *fldReplaceCount;
@property (nonatomic, strong) NSTextField *statusLabel;
- (void)doFind:(id)sender;
- (void)doCount:(id)sender;
- (void)doReplaceAndFindAgain:(id)sender;
- (void)doReplaceRest:(id)sender;
- (void)doRestorePos:(id)sender;
- (void)doSwapFR:(id)sender;
- (void)doSave:(id)sender;
- (void)doLoad:(id)sender;
@end

static TextFXFindReplaceWindowController *g_frwc = nil;
static intptr_t g_savedPosition = -1;

@implementation TextFXFindReplaceWindowController

- (instancetype)init {
    NSRect r = NSMakeRect(0, 0, 540, 620);
    NSUInteger mask = NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                    | NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable
                    | NSWindowStyleMaskUtilityWindow;
    NSPanel *w = [[NSPanel alloc] initWithContentRect:r styleMask:mask
                                              backing:NSBackingStoreBuffered defer:NO];
    w.title = @"TextFX Find/Replace";
    w.releasedWhenClosed = NO;
    [w setFrameAutosaveName:@"TextFXFindReplace"];
    if ((self = [super initWithWindow:w])) {
        [self buildUI];
        [self loadOptionsFromPrefs];
    }
    return self;
}

- (NSButton *)checkboxAt:(NSRect)r title:(NSString *)t state:(bool)on action:(SEL)a {
    NSButton *b = [[NSButton alloc] initWithFrame:r];
    b.buttonType = NSButtonTypeSwitch;
    b.title = t;
    b.state = on ? NSControlStateValueOn : NSControlStateValueOff;
    b.target = self;
    b.action = a;
    return b;
}

- (NSButton *)buttonAt:(NSRect)r title:(NSString *)t action:(SEL)a {
    NSButton *b = [[NSButton alloc] initWithFrame:r];
    b.bezelStyle = NSBezelStyleRounded;
    b.title = t;
    b.target = self;
    b.action = a;
    return b;
}

- (void)buildUI {
    NSView *cv = self.window.contentView;
    cv.autoresizesSubviews = YES;
    CGFloat W = 540, H = 620;

    // Row 1 — Autograb + Regex preset
    self.chkAutograb = [self checkboxAt:NSMakeRect(10, H-30, 200, 22)
                                  title:@"Autograb Find Text"
                                  state:prefBool(kPrefFR_Autograb, true)
                                 action:@selector(optionToggled:)];
    [cv addSubview:self.chkAutograb];

    self.regexPresets = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(220, H-30, 200, 22) pullsDown:NO];
    [self.regexPresets addItemsWithTitles:@[
        @"Select Regex…",
        @"Word \\w+",
        @"Number \\d+",
        @"Whitespace \\s+",
        @"HTML tag <[^>]+>",
        @"Quoted string \"[^\"]*\"",
        @"Email [\\w.-]+@[\\w.-]+\\.\\w+",
        @"URL https?://\\S+",
        @"Line ^.*$",
        @"Blank line ^\\s*$",
        @"IPv4 \\d{1,3}(\\.\\d{1,3}){3}",
        @"Hex 0x[0-9a-fA-F]+",
    ]];
    self.regexPresets.target = self;
    self.regexPresets.action = @selector(regexPresetChosen:);
    [cv addSubview:self.regexPresets];

    NSButton *swap = [self buttonAt:NSMakeRect(430, H-30, 100, 22) title:@"Swap-FR" action:@selector(doSwapFR:)];
    [cv addSubview:swap];

    // Row 2 — Find history + Replace history
    NSTextField *findLbl = [NSTextField labelWithString:@"Find history"];
    findLbl.frame = NSMakeRect(10, H-58, 100, 20);
    [cv addSubview:findLbl];
    self.findHistory = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(110, H-60, 180, 22) pullsDown:NO];
    self.findHistory.target = self;
    self.findHistory.action = @selector(findHistoryChosen:);
    [cv addSubview:self.findHistory];

    NSTextField *replLbl = [NSTextField labelWithString:@"Replace history"];
    replLbl.frame = NSMakeRect(300, H-58, 110, 20);
    [cv addSubview:replLbl];
    self.replaceHistory = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(410, H-60, 120, 22) pullsDown:NO];
    self.replaceHistory.target = self;
    self.replaceHistory.action = @selector(replaceHistoryChosen:);
    [cv addSubview:self.replaceHistory];

    // Find text area
    NSScrollView *findSV = [[NSScrollView alloc] initWithFrame:NSMakeRect(10, H-200, W-20, 130)];
    findSV.hasVerticalScroller = YES; findSV.borderType = NSBezelBorder;
    self.findView = [[NSTextView alloc] initWithFrame:NSMakeRect(0,0,W-20-2,130-2)];
    self.findView.font = [NSFont userFixedPitchFontOfSize:11];
    self.findView.allowsUndo = YES;
    self.findView.delegate = self;
    findSV.documentView = self.findView;
    [cv addSubview:findSV];

    // Replace text area
    NSScrollView *replSV = [[NSScrollView alloc] initWithFrame:NSMakeRect(10, H-340, W-20, 130)];
    replSV.hasVerticalScroller = YES; replSV.borderType = NSBezelBorder;
    self.replaceView = [[NSTextView alloc] initWithFrame:NSMakeRect(0,0,W-20-2,130-2)];
    self.replaceView.font = [NSFont userFixedPitchFontOfSize:11];
    self.replaceView.allowsUndo = YES;
    replSV.documentView = self.replaceView;
    [cv addSubview:replSV];

    // Buttons column (left)
    CGFloat by = H - 380;
    [cv addSubview:[self buttonAt:NSMakeRect(10, by, 100, 26) title:@"Find" action:@selector(doFind:)]];
    [cv addSubview:[self buttonAt:NSMakeRect(120, by, 100, 26) title:@"Count" action:@selector(doCount:)]];
    by -= 32;
    [cv addSubview:[self buttonAt:NSMakeRect(10, by, 100, 26) title:@"Repl&FAgain" action:@selector(doReplaceAndFindAgain:)]];
    self.fldReplaceCount = [[NSTextField alloc] initWithFrame:NSMakeRect(120, by+2, 60, 22)];
    self.fldReplaceCount.stringValue = @"1";
    [cv addSubview:self.fldReplaceCount];
    by -= 32;
    [cv addSubview:[self buttonAt:NSMakeRect(10, by, 100, 26) title:@"Replace Rest" action:@selector(doReplaceRest:)]];
    self.fldColumns = [[NSTextField alloc] initWithFrame:NSMakeRect(120, by+2, 100, 22)];
    self.fldColumns.placeholderString = @"#-# column";
    [cv addSubview:self.fldColumns];
    by -= 32;
    [cv addSubview:[self buttonAt:NSMakeRect(10, by, 100, 26) title:@"Restore Pos" action:@selector(doRestorePos:)]];
    [cv addSubview:[self buttonAt:NSMakeRect(120, by, 100, 26) title:@"Cancel" action:@selector(close)]];
    by -= 32;
    [cv addSubview:[self buttonAt:NSMakeRect(10, by, 100, 26) title:@"Load" action:@selector(doLoad:)]];
    [cv addSubview:[self buttonAt:NSMakeRect(120, by, 100, 26) title:@"Save" action:@selector(doSave:)]];

    // Direction radios
    NSBox *dirBox = [[NSBox alloc] initWithFrame:NSMakeRect(230, H-505, 110, 80)];
    dirBox.title = @"Direction";
    self.radUp   = [self checkboxAt:NSMakeRect(8, 32, 80, 22) title:@"Up"   state:prefBool(kPrefFR_DirectionUp, false) action:@selector(directionUpChosen:)];
    self.radUp.buttonType = NSButtonTypeRadio;
    self.radDown = [self checkboxAt:NSMakeRect(8, 8, 80, 22) title:@"Down" state:!prefBool(kPrefFR_DirectionUp, false) action:@selector(directionDownChosen:)];
    self.radDown.buttonType = NSButtonTypeRadio;
    [dirBox.contentView addSubview:self.radUp];
    [dirBox.contentView addSubview:self.radDown];
    [cv addSubview:dirBox];

    // Search-option checkboxes (right column)
    CGFloat cx = 360, cy = H - 380;
    self.chkMatchCase     = [self checkboxAt:NSMakeRect(cx, cy,      170, 22) title:@"Match case"        state:prefBool(kPrefFR_MatchCase,     false) action:@selector(optionToggled:)]; [cv addSubview:self.chkMatchCase];
    self.chkWholeWord     = [self checkboxAt:NSMakeRect(cx, cy-22,   170, 22) title:@"Whole word"        state:prefBool(kPrefFR_WholeWord,     false) action:@selector(optionToggled:)]; [cv addSubview:self.chkWholeWord];
    self.chkStartWord     = [self checkboxAt:NSMakeRect(cx, cy-44,   170, 22) title:@"Start word"        state:prefBool(kPrefFR_StartWord,     false) action:@selector(optionToggled:)]; [cv addSubview:self.chkStartWord];
    self.chkRegex         = [self checkboxAt:NSMakeRect(cx, cy-66,   170, 22) title:@"Regular Expr"      state:prefBool(kPrefFR_Regex,         false) action:@selector(optionToggled:)]; [cv addSubview:self.chkRegex];
    self.chkIncremental   = [self checkboxAt:NSMakeRect(cx, cy-88,   170, 22) title:@"Incremental"       state:prefBool(kPrefFR_Incremental,   false) action:@selector(optionToggled:)]; [cv addSubview:self.chkIncremental];
    self.chkSelection     = [self checkboxAt:NSMakeRect(cx, cy-110,  170, 22) title:@"Selection (NR)"    state:prefBool(kPrefFR_Selection,     false) action:@selector(optionToggled:)]; [cv addSubview:self.chkSelection];
    self.chkWrap          = [self checkboxAt:NSMakeRect(cx, cy-132,  170, 22) title:@"Wrap"              state:prefBool(kPrefFR_Wrap,          true)  action:@selector(optionToggled:)]; [cv addSubview:self.chkWrap];
    self.chkRecurseRepl   = [self checkboxAt:NSMakeRect(cx, cy-154,  170, 22) title:@"Recurse Repl"      state:prefBool(kPrefFR_RecurseRepl,   false) action:@selector(optionToggled:)]; [cv addSubview:self.chkRecurseRepl];
    self.chkOnePerLine    = [self checkboxAt:NSMakeRect(cx, cy-176,  170, 22) title:@"1 per line"        state:prefBool(kPrefFR_OnePerLine,    false) action:@selector(optionToggled:)]; [cv addSubview:self.chkOnePerLine];
    self.chkVisibleOnly   = [self checkboxAt:NSMakeRect(cx, cy-198,  170, 22) title:@"Visible Text only" state:prefBool(kPrefFR_VisibleOnly,   false) action:@selector(optionToggled:)]; [cv addSubview:self.chkVisibleOnly];
    self.chkReplMatchCase = [self checkboxAt:NSMakeRect(cx, cy-220,  170, 22) title:@"Repl match case"   state:prefBool(kPrefFR_ReplMatchCase, false) action:@selector(optionToggled:)]; [cv addSubview:self.chkReplMatchCase];

    // Status bar
    self.statusLabel = [NSTextField labelWithString:@"^I=Tab ^M=Return (UTF-8)"];
    self.statusLabel.frame = NSMakeRect(10, 6, W-20, 16);
    self.statusLabel.font = [NSFont systemFontOfSize:11];
    [cv addSubview:self.statusLabel];

    [self rebuildFindHistoryMenu];
    [self rebuildReplaceHistoryMenu];
}

- (void)rebuildFindHistoryMenu {
    [self.findHistory removeAllItems];
    [self.findHistory addItemWithTitle:@"Find history…"];
    NSArray *hist = [textFXPrefs() arrayForKey:kPrefFindHistory] ?: @[];
    for (NSString *s in hist) {
        NSString *display = s.length > 60 ? [[s substringToIndex:60] stringByAppendingString:@"…"] : s;
        [self.findHistory addItemWithTitle:[display stringByReplacingOccurrencesOfString:@"\n" withString:@"⏎"]];
        self.findHistory.lastItem.representedObject = s;
    }
}
- (void)rebuildReplaceHistoryMenu {
    [self.replaceHistory removeAllItems];
    [self.replaceHistory addItemWithTitle:@"Replace history…"];
    NSArray *hist = [textFXPrefs() arrayForKey:kPrefReplaceHistory] ?: @[];
    for (NSString *s in hist) {
        NSString *display = s.length > 60 ? [[s substringToIndex:60] stringByAppendingString:@"…"] : s;
        [self.replaceHistory addItemWithTitle:[display stringByReplacingOccurrencesOfString:@"\n" withString:@"⏎"]];
        self.replaceHistory.lastItem.representedObject = s;
    }
}

- (void)pushHistory:(NSString *)key value:(NSString *)v {
    if (v.length == 0) return;
    NSMutableArray *hist = [([textFXPrefs() arrayForKey:key] ?: @[]) mutableCopy];
    [hist removeObject:v];
    [hist insertObject:v atIndex:0];
    if (hist.count > MAX_FR_HISTORY) [hist removeObjectsInRange:NSMakeRange(MAX_FR_HISTORY, hist.count - MAX_FR_HISTORY)];
    [textFXPrefs() setObject:hist forKey:key];
}

- (void)loadOptionsFromPrefs {
    self.chkAutograb.state      = prefBool(kPrefFR_Autograb, true)     ? NSControlStateValueOn : NSControlStateValueOff;
    self.chkMatchCase.state     = prefBool(kPrefFR_MatchCase, false)   ? NSControlStateValueOn : NSControlStateValueOff;
    self.chkWholeWord.state     = prefBool(kPrefFR_WholeWord, false)   ? NSControlStateValueOn : NSControlStateValueOff;
    self.chkStartWord.state     = prefBool(kPrefFR_StartWord, false)   ? NSControlStateValueOn : NSControlStateValueOff;
    self.chkRegex.state         = prefBool(kPrefFR_Regex, false)       ? NSControlStateValueOn : NSControlStateValueOff;
    self.chkIncremental.state   = prefBool(kPrefFR_Incremental, false) ? NSControlStateValueOn : NSControlStateValueOff;
    self.chkSelection.state     = prefBool(kPrefFR_Selection, false)   ? NSControlStateValueOn : NSControlStateValueOff;
    self.chkWrap.state          = prefBool(kPrefFR_Wrap, true)         ? NSControlStateValueOn : NSControlStateValueOff;
    self.chkRecurseRepl.state   = prefBool(kPrefFR_RecurseRepl, false) ? NSControlStateValueOn : NSControlStateValueOff;
    self.chkOnePerLine.state    = prefBool(kPrefFR_OnePerLine, false)  ? NSControlStateValueOn : NSControlStateValueOff;
    self.chkVisibleOnly.state   = prefBool(kPrefFR_VisibleOnly, false) ? NSControlStateValueOn : NSControlStateValueOff;
    self.chkReplMatchCase.state = prefBool(kPrefFR_ReplMatchCase, false)? NSControlStateValueOn : NSControlStateValueOff;
}

- (void)optionToggled:(NSButton *)sender {
    setPrefBool(kPrefFR_Autograb,     self.chkAutograb.state    == NSControlStateValueOn);
    setPrefBool(kPrefFR_MatchCase,    self.chkMatchCase.state   == NSControlStateValueOn);
    setPrefBool(kPrefFR_WholeWord,    self.chkWholeWord.state   == NSControlStateValueOn);
    setPrefBool(kPrefFR_StartWord,    self.chkStartWord.state   == NSControlStateValueOn);
    setPrefBool(kPrefFR_Regex,        self.chkRegex.state       == NSControlStateValueOn);
    setPrefBool(kPrefFR_Incremental,  self.chkIncremental.state == NSControlStateValueOn);
    setPrefBool(kPrefFR_Selection,    self.chkSelection.state   == NSControlStateValueOn);
    setPrefBool(kPrefFR_Wrap,         self.chkWrap.state        == NSControlStateValueOn);
    setPrefBool(kPrefFR_RecurseRepl,  self.chkRecurseRepl.state == NSControlStateValueOn);
    setPrefBool(kPrefFR_OnePerLine,   self.chkOnePerLine.state  == NSControlStateValueOn);
    setPrefBool(kPrefFR_VisibleOnly,  self.chkVisibleOnly.state == NSControlStateValueOn);
    setPrefBool(kPrefFR_ReplMatchCase,self.chkReplMatchCase.state == NSControlStateValueOn);
    // Incremental search: do find as user edits.
    if (sender == self.chkIncremental && self.chkIncremental.state == NSControlStateValueOn)
        [self doFind:nil];
}

- (void)directionUpChosen:(id)sender   { self.radUp.state = NSControlStateValueOn;  self.radDown.state = NSControlStateValueOff; setPrefBool(kPrefFR_DirectionUp, true); }
- (void)directionDownChosen:(id)sender { self.radUp.state = NSControlStateValueOff; self.radDown.state = NSControlStateValueOn;  setPrefBool(kPrefFR_DirectionUp, false); }

- (void)textDidChange:(NSNotification *)n {
    if (n.object == self.findView
        && self.chkIncremental.state == NSControlStateValueOn) {
        [self doFind:nil];
    }
}

- (void)findHistoryChosen:(NSPopUpButton *)pop {
    NSString *s = pop.selectedItem.representedObject;
    if (s.length) self.findView.string = s;
    [pop selectItemAtIndex:0];
}
- (void)replaceHistoryChosen:(NSPopUpButton *)pop {
    NSString *s = pop.selectedItem.representedObject;
    if (s.length) self.replaceView.string = s;
    [pop selectItemAtIndex:0];
}
- (void)regexPresetChosen:(NSPopUpButton *)pop {
    if (pop.indexOfSelectedItem == 0) return;
    NSString *t = pop.selectedItem.title;
    // The preset stored in title is "Label pattern"; pattern is everything
    // after the first space.
    NSRange sp = [t rangeOfString:@" "];
    if (sp.location == NSNotFound) return;
    NSString *pat = [t substringFromIndex:NSMaxRange(sp)];
    self.findView.string = pat;
    self.chkRegex.state = NSControlStateValueOn;
    setPrefBool(kPrefFR_Regex, true);
    [pop selectItemAtIndex:0];
}

- (NSString *)findText    { return self.findView.string ?: @""; }
- (NSString *)replaceText { return self.replaceView.string ?: @""; }

// Bridge to plain-C find/replace primitives below.
- (void)doSwapFR:(id)sender {
    NSString *f = self.findView.string ?: @"";
    NSString *r = self.replaceView.string ?: @"";
    self.findView.string = r;
    self.replaceView.string = f;
}
- (void)doSave:(id)sender    { [self pushHistory:kPrefFindHistory value:self.findView.string]; [self pushHistory:kPrefReplaceHistory value:self.replaceView.string]; [self rebuildFindHistoryMenu]; [self rebuildReplaceHistoryMenu]; self.statusLabel.stringValue = @"Saved to history"; }
- (void)doLoad:(id)sender    {
    NSArray *fh = [textFXPrefs() arrayForKey:kPrefFindHistory] ?: @[];
    NSArray *rh = [textFXPrefs() arrayForKey:kPrefReplaceHistory] ?: @[];
    if (fh.count) self.findView.string = fh.firstObject;
    if (rh.count) self.replaceView.string = rh.firstObject;
    self.statusLabel.stringValue = @"Loaded most-recent from history";
}
- (void)doRestorePos:(id)sender {
    if (g_savedPosition < 0) { NSBeep(); return; }
    NppHandle h = getCurScintilla(); if (!h) return;
    sci(h, SCI_GOTOPOS, (uintptr_t)g_savedPosition);
}

// Use NSRegularExpression for regex; std::string find for plain.
- (NSRange)findInString:(NSString *)haystack
                 needle:(NSString *)needle
                  range:(NSRange)searchRange
              backwards:(BOOL)backwards
            wholeWordOK:(BOOL)wholeWord
            startWordOK:(BOOL)startWord
                  regex:(BOOL)regex
              matchCase:(BOOL)matchCase
            captures:(NSArray<NSString *> * _Nullable __autoreleasing * _Nullable)outCaptures {
    if (needle.length == 0) return NSMakeRange(NSNotFound, 0);

    if (regex) {
        NSRegularExpressionOptions opts = matchCase ? 0 : NSRegularExpressionCaseInsensitive;
        NSError *err = nil;
        NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:needle options:opts error:&err];
        if (!re) { self.statusLabel.stringValue = [@"Regex: " stringByAppendingString:err.localizedDescription ?: @"bad"]; return NSMakeRange(NSNotFound, 0); }
        NSArray<NSTextCheckingResult *> *matches = [re matchesInString:haystack options:0 range:searchRange];
        if (!matches.count) return NSMakeRange(NSNotFound, 0);
        NSTextCheckingResult *m = backwards ? matches.lastObject : matches.firstObject;
        if (outCaptures) {
            NSMutableArray *caps = [NSMutableArray array];
            for (NSUInteger i = 0; i < m.numberOfRanges; i++) {
                NSRange rr = [m rangeAtIndex:i];
                [caps addObject:(rr.location == NSNotFound ? @"" : [haystack substringWithRange:rr])];
            }
            *outCaptures = caps;
        }
        return m.range;
    }

    NSStringCompareOptions opts = (matchCase ? 0 : NSCaseInsensitiveSearch)
                                | (backwards ? NSBackwardsSearch : 0);
    NSRange r = [haystack rangeOfString:needle options:opts range:searchRange];
    while (r.location != NSNotFound && (wholeWord || startWord)) {
        BOOL lOK = (r.location == 0) || ![[NSCharacterSet alphanumericCharacterSet] characterIsMember:[haystack characterAtIndex:r.location - 1]];
        BOOL rOK = (NSMaxRange(r) == haystack.length) || ![[NSCharacterSet alphanumericCharacterSet] characterIsMember:[haystack characterAtIndex:NSMaxRange(r)]];
        BOOL ok = startWord ? lOK : (lOK && rOK);
        if (ok) break;
        // Slide past this rejected match.
        if (backwards) {
            if (r.location == 0) return NSMakeRange(NSNotFound, 0);
            searchRange = NSMakeRange(searchRange.location, r.location - searchRange.location);
        } else {
            NSUInteger newStart = r.location + 1;
            if (newStart >= searchRange.location + searchRange.length) return NSMakeRange(NSNotFound, 0);
            searchRange = NSMakeRange(newStart, searchRange.location + searchRange.length - newStart);
        }
        r = [haystack rangeOfString:needle options:opts range:searchRange];
    }
    return r;
}

- (void)doFind:(id)sender {
    NppHandle h = getCurScintilla(); if (!h) return;
    NSString *needle = [self findText];
    if (!needle.length) { NSBeep(); return; }
    [self pushHistory:kPrefFindHistory value:needle];
    [self rebuildFindHistoryMenu];

    bool ws; std::string buf = getTextOrSelection(h, ws);
    // For "Selection (NR)" option we restrict to current selection; otherwise
    // search the full document.
    NSString *hay;
    NSUInteger baseOffset = 0;
    if (self.chkSelection.state == NSControlStateValueOn && ws) {
        hay = [NSString stringWithUTF8String:buf.c_str()];
        baseOffset = (NSUInteger)sci(h, SCI_GETSELECTIONSTART);
    } else {
        intptr_t docLen = sci(h, SCI_GETLENGTH);
        std::string all(docLen + 1, 0);
        sci(h, SCI_GETTEXT, (uintptr_t)(docLen + 1), (intptr_t)all.data());
        all.resize(docLen);
        hay = [NSString stringWithUTF8String:all.c_str()];
    }
    intptr_t caret = sci(h, SCI_GETCURRENTPOS) - (intptr_t)baseOffset;
    BOOL backwards = self.radUp.state == NSControlStateValueOn;
    NSRange searchRange = backwards
        ? NSMakeRange(0, (NSUInteger)caret)
        : NSMakeRange((NSUInteger)caret, hay.length - (NSUInteger)caret);
    NSRange m = [self findInString:hay needle:needle range:searchRange backwards:backwards
                       wholeWordOK:(self.chkWholeWord.state == NSControlStateValueOn)
                       startWordOK:(self.chkStartWord.state == NSControlStateValueOn)
                             regex:(self.chkRegex.state == NSControlStateValueOn)
                         matchCase:(self.chkMatchCase.state == NSControlStateValueOn)
                          captures:NULL];
    if (m.location == NSNotFound) {
        if (self.chkWrap.state == NSControlStateValueOn) {
            m = [self findInString:hay needle:needle range:NSMakeRange(0, hay.length) backwards:backwards
                       wholeWordOK:(self.chkWholeWord.state == NSControlStateValueOn)
                       startWordOK:(self.chkStartWord.state == NSControlStateValueOn)
                             regex:(self.chkRegex.state == NSControlStateValueOn)
                         matchCase:(self.chkMatchCase.state == NSControlStateValueOn)
                          captures:NULL];
        }
        if (m.location == NSNotFound) { self.statusLabel.stringValue = @"Not found"; NSBeep(); return; }
        self.statusLabel.stringValue = @"Wrapped";
    } else {
        self.statusLabel.stringValue = [NSString stringWithFormat:@"Match at %lu", (unsigned long)(baseOffset + m.location)];
    }
    g_savedPosition = sci(h, SCI_GETCURRENTPOS);
    NSUInteger absStart = baseOffset + m.location;
    NSUInteger absEnd   = absStart + m.length;
    sci(h, SCI_SETSEL, (uintptr_t)absStart, (intptr_t)absEnd);
    sci(h, SCI_SCROLLCARET);
}

- (void)doCount:(id)sender {
    NppHandle h = getCurScintilla(); if (!h) return;
    NSString *needle = [self findText];
    if (!needle.length) return;
    intptr_t docLen = sci(h, SCI_GETLENGTH);
    std::string all(docLen + 1, 0);
    sci(h, SCI_GETTEXT, (uintptr_t)(docLen + 1), (intptr_t)all.data());
    all.resize(docLen);
    NSString *hay = [NSString stringWithUTF8String:all.c_str()];
    NSRange r = NSMakeRange(0, hay.length);
    int n = 0;
    while (true) {
        NSRange m = [self findInString:hay needle:needle range:r backwards:NO
                           wholeWordOK:(self.chkWholeWord.state == NSControlStateValueOn)
                           startWordOK:(self.chkStartWord.state == NSControlStateValueOn)
                                 regex:(self.chkRegex.state == NSControlStateValueOn)
                             matchCase:(self.chkMatchCase.state == NSControlStateValueOn)
                              captures:NULL];
        if (m.location == NSNotFound) break;
        n++;
        NSUInteger next = m.location + std::max((NSUInteger)1, m.length);
        if (next >= hay.length) break;
        r = NSMakeRange(next, hay.length - next);
    }
    self.statusLabel.stringValue = [NSString stringWithFormat:@"%d match%@", n, n == 1 ? @"" : @"es"];
}

// $1..$9 substitution for regex capture groups.
static NSString *expandReplacement(NSString *replPattern, NSArray<NSString *> *caps) {
    NSMutableString *out = [NSMutableString string];
    NSUInteger i = 0;
    while (i < replPattern.length) {
        unichar c = [replPattern characterAtIndex:i];
        if (c == '\\' && i + 1 < replPattern.length) {
            unichar n = [replPattern characterAtIndex:i+1];
            if (n >= '0' && n <= '9') {
                NSUInteger idx = n - '0';
                if (idx < caps.count) [out appendString:caps[idx]];
                i += 2; continue;
            }
            if (n == 'n') { [out appendString:@"\n"]; i += 2; continue; }
            if (n == 't') { [out appendString:@"\t"]; i += 2; continue; }
            if (n == 'r') { [out appendString:@"\r"]; i += 2; continue; }
            if (n == '\\') { [out appendString:@"\\"]; i += 2; continue; }
        }
        [out appendFormat:@"%C", c];
        i++;
    }
    return out;
}

- (void)doReplaceAndFindAgain:(id)sender {
    NppHandle h = getCurScintilla(); if (!h) return;
    NSString *needle = [self findText];
    NSString *repl   = [self replaceText];
    if (!needle.length) return;
    [self pushHistory:kPrefFindHistory value:needle];
    if (repl.length) [self pushHistory:kPrefReplaceHistory value:repl];
    [self rebuildFindHistoryMenu]; [self rebuildReplaceHistoryMenu];

    int count = std::max(1, self.fldReplaceCount.intValue);
    for (int k = 0; k < count; k++) {
        intptr_t selA = sci(h, SCI_GETSELECTIONSTART);
        intptr_t selB = sci(h, SCI_GETSELECTIONEND);
        if (selA != selB) {
            // Replace current selection only if it actually matches.
            intptr_t selLenSz = sci(h, SCI_GETSELTEXT, 0, 0);
            std::string buf(selLenSz > 0 ? selLenSz : 1, 0);
            if (selLenSz > 0) sci(h, SCI_GETSELTEXT, 0, (intptr_t)buf.data());
            buf.resize(strlen(buf.c_str()));
            NSString *cur = [NSString stringWithUTF8String:buf.c_str()];
            NSArray *caps = nil;
            NSRange chk = [self findInString:cur needle:needle range:NSMakeRange(0, cur.length) backwards:NO
                                 wholeWordOK:NO startWordOK:NO
                                       regex:(self.chkRegex.state == NSControlStateValueOn)
                                   matchCase:(self.chkMatchCase.state == NSControlStateValueOn)
                                    captures:&caps];
            if (chk.location == 0 && chk.length == cur.length) {
                NSString *finalRepl = (self.chkRegex.state == NSControlStateValueOn) ? expandReplacement(repl, caps) : repl;
                sci(h, SCI_REPLACESEL, 0, (intptr_t)finalRepl.UTF8String);
            }
        }
        [self doFind:nil];
    }
}

- (void)doReplaceRest:(id)sender {
    NppHandle h = getCurScintilla(); if (!h) return;
    NSString *needle = [self findText];
    NSString *repl   = [self replaceText];
    if (!needle.length) return;
    [self pushHistory:kPrefFindHistory value:needle];
    if (repl.length) [self pushHistory:kPrefReplaceHistory value:repl];
    [self rebuildFindHistoryMenu]; [self rebuildReplaceHistoryMenu];

    intptr_t startPos = sci(h, SCI_GETCURRENTPOS);
    intptr_t docLen   = sci(h, SCI_GETLENGTH);
    std::string all(docLen + 1, 0);
    sci(h, SCI_GETTEXT, (uintptr_t)(docLen + 1), (intptr_t)all.data());
    all.resize(docLen);
    NSString *hay = [NSString stringWithUTF8String:all.c_str()];
    NSRange r = NSMakeRange((NSUInteger)startPos, hay.length - (NSUInteger)startPos);
    BOOL onePerLine = (self.chkOnePerLine.state == NSControlStateValueOn);
    BOOL recurse    = (self.chkRecurseRepl.state == NSControlStateValueOn);
    int replaced = 0;
    NSUInteger lastLine = NSNotFound;
    sci(h, SCI_BEGINUNDOACTION);
    while (true) {
        NSArray *caps = nil;
        NSRange m = [self findInString:hay needle:needle range:r backwards:NO
                           wholeWordOK:(self.chkWholeWord.state == NSControlStateValueOn)
                           startWordOK:(self.chkStartWord.state == NSControlStateValueOn)
                                 regex:(self.chkRegex.state == NSControlStateValueOn)
                             matchCase:(self.chkMatchCase.state == NSControlStateValueOn)
                              captures:&caps];
        if (m.location == NSNotFound) break;
        NSString *replOut = (self.chkRegex.state == NSControlStateValueOn) ? expandReplacement(repl, caps) : repl;
        if (onePerLine) {
            // Skip if this is another match on a line we already replaced once.
            NSUInteger line = 0, idx = 0;
            for (NSUInteger i = 0; i < m.location && i < hay.length; i++) if ([hay characterAtIndex:i] == '\n') line++;
            (void)idx;
            if (line == lastLine) { r = NSMakeRange(m.location + std::max((NSUInteger)1, m.length), hay.length - (m.location + std::max((NSUInteger)1, m.length))); continue; }
            lastLine = line;
        }
        // Apply the replacement.
        [hay isKindOfClass:NSString.class];
        NSString *prefix = [hay substringToIndex:m.location];
        NSString *suffix = [hay substringFromIndex:NSMaxRange(m)];
        hay = [[prefix stringByAppendingString:replOut] stringByAppendingString:suffix];
        replaced++;
        NSUInteger nextStart = recurse ? m.location : m.location + replOut.length;
        if (nextStart >= hay.length) break;
        r = NSMakeRange(nextStart, hay.length - nextStart);
    }
    if (replaced > 0) {
        sci(h, SCI_SETSEL, (uintptr_t)startPos, (intptr_t)docLen);
        sci(h, SCI_REPLACESEL, 0, (intptr_t)[[hay substringFromIndex:(NSUInteger)startPos] UTF8String]);
    }
    sci(h, SCI_ENDUNDOACTION);
    self.statusLabel.stringValue = [NSString stringWithFormat:@"%d replacement%@", replaced, replaced == 1 ? @"" : @"s"];
}

- (void)windowWillClose:(NSNotification *)n {
    // Persist current option state so re-open restores it.
    [self optionToggled:nil];
}

@end

static void doShowFindReplace() {
    @autoreleasepool {
        if (!g_frwc) g_frwc = [[TextFXFindReplaceWindowController alloc] init];
        // Autograb: prime the find field with current selection.
        if (prefBool(kPrefFR_Autograb, true)) {
            NppHandle h = getCurScintilla();
            if (h) {
                std::string sel = getSelection(h);
                if (sel.size() && sel.size() < 4096) {
                    g_frwc.findView.string = [NSString stringWithUTF8String:sel.c_str()];
                }
            }
        }
        [g_frwc showWindow:nil];
        [g_frwc.window makeKeyAndOrderFront:nil];
    }
}
static void pffindreplace() { doShowFindReplace(); }


static void initFuncItem(int idx, const char *name, PFUNCPLUGINCMD func) {
    strlcpy(funcItem[idx]._itemName, name, NPP_MENU_ITEM_SIZE);
    // The macOS host treats `_pFunc == NULL` as a menu separator (see
    // NppPluginManager.mm:430). Pass nullptr for "-" entries so they render
    // as real NSMenuItem separators instead of a literal dash row.
    bool isSep = name && name[0] == '-' && name[1] == '\0';
    funcItem[idx]._pFunc = isSep ? nullptr : func;
    funcItem[idx]._init2Check = false;
    funcItem[idx]._pShKey = nullptr;
}

extern "C" NPP_EXPORT void setInfo(NppData data) {
    nppData = data;

    int i = 0;
    // --- TextFX Quick ---
    initFuncItem(i++, "Mark Word or Find Reverse", pfMarkWordFindReverse);
    initFuncItem(i++, "Mark Word or Find Forward", pfMarkWordFindForward);
    initFuncItem(i++, "Duplicate Line or Block", pfDuplicateLineOrBlock);
    initFuncItem(i++, "-", pfSeparator);

    // --- TextFX Convert: Quotes ---
    initFuncItem(i++, "Convert quotes to \"", pfconvert1q2q);
    initFuncItem(i++, "Convert quotes to '", pfconvert2q1q);
    initFuncItem(i++, "Swap quotes (\" <-> ')", pfconvertqtswap);
    initFuncItem(i++, "Drop quotes \" & '", pfconvertqtdrop);
    initFuncItem(i++, "-", pfSeparator);

    // --- Escape/Unescape ---
    initFuncItem(i++, "Escape \" to \\\"", pfconvertescapesq);
    initFuncItem(i++, "Escape ' to \\'", pfconvertescape1qs1q);
    initFuncItem(i++, "Escape ' to \\\"", pfconvertescape1qsq);
    initFuncItem(i++, "Escape both \" & ' to \\\" & \\'", pfconvertescapeboth);
    initFuncItem(i++, "Unescape \\\" to \"", pfconvertunescapesq);
    initFuncItem(i++, "Unescape \\' to '", pfconvertunescapes1q1q);
    initFuncItem(i++, "Unescape \\\" to '", pfconvertunescapesq1q);
    initFuncItem(i++, "Unescape both \\\" & \\' to \" & '", pfconvertunescapeboth);
    initFuncItem(i++, "Escape \" to \"\"", pfconvertescape2q22q);
    initFuncItem(i++, "Escape ' to \"\"", pfconvertescape1q22q);
    initFuncItem(i++, "Unescape \"\" to \"", pfconvertunescape22q2q);
    initFuncItem(i++, "Unescape \"\" to '", pfconvertunescape22q1q);
    initFuncItem(i++, "-", pfSeparator);

    // --- Case conversion ---
    initFuncItem(i++, "UPPER CASE", pfconvertuppercase);
    initFuncItem(i++, "lower case", pfconvertlowercase);
    initFuncItem(i++, "Proper Case", pfconvertpropercase);
    initFuncItem(i++, "Sentence case.", pfconvertsentencecase);
    initFuncItem(i++, "iNVERT cASE", pfconvertinvertcase);
    initFuncItem(i++, "Zap all characters to space", pfzapspace);
    initFuncItem(i++, "Zap all non printable to #", pfzapnonprint);
    initFuncItem(i++, "-", pfSeparator);

    // --- HTML/URI encoding ---
    initFuncItem(i++, "Encode HTML (&<>\")", pfencodeHTML);
    initFuncItem(i++, "Encode URI Component", pfencodeURIcomponent);
    initFuncItem(i++, "Decode URI Component", pfdecodeURIcomponent);
    initFuncItem(i++, "Strip HTML tags (table tabs)", pfstripHTMLtags);
    initFuncItem(i++, "Strip HTML tags (no tabs)", pfstripHTMLnotabs);
    initFuncItem(i++, "ROT13 Text", pfrot13);
    initFuncItem(i++, "Convert text to code command", pfprepostpendlines);
    initFuncItem(i++, "-", pfSeparator);

    // --- Number conversion ---
    initFuncItem(i++, "Decimal to Binary", pfconvertdecimal2binary);
    initFuncItem(i++, "Decimal to Octal", pfconvertdecimal2octal);
    initFuncItem(i++, "Decimal to Hex", pfconvertdecimal2hex);
    initFuncItem(i++, "Hex to Decimal", pfconverthex2decimal);
    initFuncItem(i++, "Octal to Decimal", pfconvertoctal2decimal);
    initFuncItem(i++, "Binary to Decimal", pfconvertbinary2decimal);
    initFuncItem(i++, "C-style Number to Decimal", pfconvertcnum2decimal);
    initFuncItem(i++, "-", pfSeparator);

    // --- Hex conversion ---
    initFuncItem(i++, "Convert text to Hex-16", pftohex16);
    initFuncItem(i++, "Convert text to Hex-32", pftohex32);
    initFuncItem(i++, "Convert text to Hex-64", pftohex64);
    initFuncItem(i++, "Convert text to Hex-128", pftohex128);
    initFuncItem(i++, "Convert hex byte runs to LE-WORDS", pfhexbyterunstolittlendian2);
    initFuncItem(i++, "Convert hex byte runs to LE-DWORDS", pfhexbyterunstolittlendian4);
    initFuncItem(i++, "Convert LE-words to hex byte runs", pflittlendiantohexbyteruns);
    initFuncItem(i++, "Convert Hex to text", pffromhex);
    initFuncItem(i++, "-", pfSeparator);

    // --- Tools ---
    initFuncItem(i++, "Sort lines case sensitive", pfqsortlinesc);
    initFuncItem(i++, "Sort lines case insensitive", pfqsortlinesnc);
    initFuncItem(i++, "Insert Line Numbers", pfinsertlinenumbers);
    initFuncItem(i++, "Delete Line Numbers or First Word", pfdeletefirstword);
    initFuncItem(i++, "Insert Ruler", pfinsertruler);
    initFuncItem(i++, "Word Count", pfwordcount);
    initFuncItem(i++, "Add up numbers", pfaddup);
    initFuncItem(i++, "Base64 Encode", pfbase64encode);
    initFuncItem(i++, "Base64 Decode", pfbase64decode);
    initFuncItem(i++, "Empty Undo Buffer", pfemptyundobuffer);
    initFuncItem(i++, "-", pfSeparator);

    // --- Edit ---
    initFuncItem(i++, "Trim Trailing Spaces", pftrimtrailingspace);
    initFuncItem(i++, "Delete Blank Lines", pfdeleteblanklines);
    initFuncItem(i++, "Delete Surplus Blank Lines", pfdeleteblanklines2);
    initFuncItem(i++, "Reindent C++ code", pfreindentcode);
    initFuncItem(i++, "Leading space/tab conversion", pfspace2tabs);
    initFuncItem(i++, "Indent text sticky left margin", pfindentlines);
    initFuncItem(i++, "Indent & surround { lines }", pfindentlinessurround);
    initFuncItem(i++, "Unwrap Text", pfunwraptext);
    initFuncItem(i++, "ReWrap Text to (Clipboard) width", pfrewraptext);
    initFuncItem(i++, "Line up multiple lines by (,)", pflineupcomma);
    initFuncItem(i++, "Line up multiple lines by (=)", pflineupequals);
    initFuncItem(i++, "Line up by (Clipboard Character)", pflineupclipboard);
    initFuncItem(i++, "Split lines at char (VB)", pfsplitlinesatchvb);
    initFuncItem(i++, "Split lines at char (C)", pfsplitlinesatchc);
    initFuncItem(i++, "-", pfSeparator);

    // --- Encoding ---
    initFuncItem(i++, "Convert EBCDIC to ASCII", pfEBCDIC2ascii);
    initFuncItem(i++, "Convert ASCII to EBCDIC", pfascii2EBCDIC);
    initFuncItem(i++, "Convert KOI8-R to CP1251", pfKOI8_Rtocp1251);
    initFuncItem(i++, "Convert CP1251 to KOI8-R", pfcp1251toKOI8_R);
    initFuncItem(i++, "Date & Time - short format", pfinsertShortDateTime);
    initFuncItem(i++, "Date & Time - long format", pfinsertLongDateTime);
    initFuncItem(i++, "-", pfSeparator);

    // --- Brace matching ---
    initFuncItem(i++, "Find matching { ( [ < Brace > ] ) }", pffindmatchchar);
    initFuncItem(i++, "Mark to matching { ( [ < Brace > ] ) }", pfmarkmatchchar);
    initFuncItem(i++, "Delete Marked { ( [ < Brace > ] ) } Pair", pfdeletebracepair);
    initFuncItem(i++, "Mark lines to matching { ( [ < Brace > ] ) }", pfmarkmatchline);
    initFuncItem(i++, "-", pfSeparator);

    // --- Mark-Word modifiers (checkable toggles) ---
    initFuncItem(i++, "+Mark Word case sensitive", pfMarkWordFindCaseSensitive);
    initFuncItem(i++, "+Mark Word whole words", pfMarkWordFindWholeWord);

    // --- Sort modifiers (checkable toggles) ---
    initFuncItem(i++, "+Sort ascending", pfSortAscending);
    initFuncItem(i++, "+Sort outputs only UNIQUE lines", pfSortLinesUnique);
    initFuncItem(i++, "-", pfSeparator);

    // --- Column / Block editing ---
    initFuncItem(i++, "Fill Down Insert", pffilldownins);
    initFuncItem(i++, "Fill Down Overwrite", pffilldownover);
    initFuncItem(i++, "Insert (Clipboard) through lines", pfinsertclipboardcolumn);
    initFuncItem(i++, "-", pfSeparator);

    // --- Quoted-string strip/kill ---
    initFuncItem(i++, "Strip unquoted text (VB)", pffindqtstringvb);
    initFuncItem(i++, "Strip unquoted text (C)", pffindqtstringc);
    initFuncItem(i++, "Kill unquoted (VB) whitespace", pfkillwhitenonqtvb);
    initFuncItem(i++, "Kill unquoted (C) whitespace", pfkillwhitenonqtc);
    initFuncItem(i++, "-", pfSeparator);

    // --- Visibility: show / hide lines ---
    initFuncItem(i++, "Show Between-Selected or All-Reset Lines", pfvizshowselectedalllines);
    initFuncItem(i++, "Hide Between-Selected or All-Reset Lines", pfvizhideselectedalllines);
    initFuncItem(i++, "Invert Visibility Between-Selected or All Lines", pfvizinvertselectedalllines);
    initFuncItem(i++, "Hide Lines with (Clipboard) text", pfvizhidecliplines);
    initFuncItem(i++, "Hide Lines without (Clipboard) text", pfvizhideclipclines);
    initFuncItem(i++, "Show Lines with (Clipboard) text", pfvizshowcliplines);
    initFuncItem(i++, "Show Lines without (Clipboard) text", pfvizshowclipclines);
    initFuncItem(i++, "Show More Lines around my position", pfvizshowmorelines);
    initFuncItem(i++, "-", pfSeparator);

    // --- Visibility: cut / copy / delete on visible-or-invisible portion ---
    initFuncItem(i++, "Copy Visible Selection", pfvizcopyvisible);
    initFuncItem(i++, "Cut Visible Selection", pfvizcutvisible);
    initFuncItem(i++, "Delete Visible Selection", pfvizdeletevisible);
    initFuncItem(i++, "Copy Invisible Selection", pfvizcopyinvisible);
    initFuncItem(i++, "Cut Invisible Selection", pfvizcutinvisible);
    initFuncItem(i++, "Delete Invisible Selection", pfvizdeleteinvisible);
    initFuncItem(i++, "-", pfSeparator);

    // --- Visibility: text-search modifiers (checkable toggles) ---
    initFuncItem(i++, "+Viz Text Search Case Sensitive", pfVizCaseSensitive);
    initFuncItem(i++, "+Viz Text Search Whole Words", pfVizWholeWords);
    initFuncItem(i++, "+Viz Text Search Regex", pfVizRegex);
    initFuncItem(i++, "-", pfSeparator);

    // --- Misc ---
    initFuncItem(i++, "Insert ASCII Chart or Character", pfinsertasciichart);
    initFuncItem(i++, "UUdecode", pfuudecode);
    initFuncItem(i++, "-", pfSeparator);

    // --- Find/Replace dialog (centerpiece) ---
    initFuncItem(i++, "Find/Replace…", pffindreplace);
    initFuncItem(i++, "-", pfSeparator);

    initFuncItem(i++, "About TextFX", pfabout);
}

extern "C" NPP_EXPORT const char *getName() {
    return PLUGIN_NAME;
}

extern "C" NPP_EXPORT FuncItem *getFuncsArray(int *nbF) {
    *nbF = NB_FUNC;
    return funcItem;
}

extern "C" NPP_EXPORT void beNotified(SCNotification *n) {
    if (n->nmhdr.code == NPPN_READY) {
        // Snapshot persisted toggle state, then capture host-assigned cmdIDs
        // for the toggle items so future NPPM_SETMENUITEMCHECK calls land on
        // the right menu rows. Finally seed each menu row's checkmark from
        // the loaded state.
        loadToggleState();
        for (int i = 0; i < NB_FUNC; i++) {
            if      (funcItem[i]._pFunc == pfSortAscending)             g_cmdIdSortAsc    = funcItem[i]._cmdID;
            else if (funcItem[i]._pFunc == pfSortLinesUnique)           g_cmdIdSortUnique = funcItem[i]._cmdID;
            else if (funcItem[i]._pFunc == pfMarkWordFindCaseSensitive) g_cmdIdMarkCase   = funcItem[i]._cmdID;
            else if (funcItem[i]._pFunc == pfMarkWordFindWholeWord)     g_cmdIdMarkWhole  = funcItem[i]._cmdID;
            else if (funcItem[i]._pFunc == pfVizCaseSensitive)          g_cmdIdVizCase    = funcItem[i]._cmdID;
            else if (funcItem[i]._pFunc == pfVizWholeWords)             g_cmdIdVizWhole   = funcItem[i]._cmdID;
            else if (funcItem[i]._pFunc == pfVizRegex)                  g_cmdIdVizRegex   = funcItem[i]._cmdID;
        }
        syncToggleChecks();
    }
}

extern "C" NPP_EXPORT intptr_t messageProc(uint32_t msg, uintptr_t wParam, intptr_t lParam) {
    (void)msg; (void)wParam; (void)lParam;
    return 1;
}
