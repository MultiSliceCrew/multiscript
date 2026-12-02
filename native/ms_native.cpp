#include <string.h>
#include <string>

namespace multiscript_native
{
static const char *PUNCT3[] = {"...", "**=", "??=", "<<=", ">>=", 0};
static const char *PUNCT2[] = {"|>", "=>", "==", "!=", "<=", ">=", "&&", "||", "??", "?.", "+=", "-=", "*=", "/=", "%=", "&=", "|=", "^=", "++", "--", "**", "<<", ">>", 0};
static const char *PUNCT1 = "+-*/%=<>!&|^~?:.,;()[]{}@";

enum
{
  TOKEN_EOF = 0,
  TOKEN_IDENT = 1,
  TOKEN_NUMBER = 2,
  TOKEN_STRING = 3,
  TOKEN_PUNCT = 5
};

enum
{
  LEX_OK = 0,
  LEX_UNTERMINATED_COMMENT = 1,
  LEX_UNTERMINATED_STRING = 2,
  LEX_UNEXPECTED_CHAR = 3
};

static inline bool identStart(unsigned char c)
{
  return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c == '_' || c >= 128;
}

static inline bool digit(unsigned char c)
{
  return c >= '0' && c <= '9';
}

static inline bool hexDigit(unsigned char c)
{
  return digit(c) || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F');
}

struct Lexer
{
  const unsigned char *src;
  int len;
  int pos;
  int line;
  ::Array<int> types;
  ::Array<int> lines;
  ::Array< ::String> texts;

  inline unsigned char at(int index) const
  {
    return index < len ? src[index] : 0;
  }

  void push(int type, int start, int end, int tokenLine)
  {
    types->push(type);
    lines->push(tokenLine);
    texts->push(::String::create((const char *)src + start, end - start));
  }

  int skipSpace()
  {
    while (pos < len)
    {
      unsigned char c = src[pos];
      if (c == '\n')
      {
        line++;
        pos++;
      }
      else if (c == ' ' || c == '\t' || c == '\r')
      {
        pos++;
      }
      else if (c == '/' && at(pos + 1) == '/')
      {
        while (pos < len && src[pos] != '\n') pos++;
      }
      else if (c == '/' && at(pos + 1) == '*')
      {
        pos += 2;
        while (pos < len && !(src[pos] == '*' && at(pos + 1) == '/'))
        {
          if (src[pos] == '\n') line++;
          pos++;
        }
        if (pos >= len) return LEX_UNTERMINATED_COMMENT;
        pos += 2;
      }
      else
      {
        break;
      }
    }
    return LEX_OK;
  }

  void readNumber()
  {
    if (at(pos) == '0' && (at(pos + 1) == 'x' || at(pos + 1) == 'X'))
    {
      pos += 2;
      while (pos < len && (hexDigit(src[pos]) || src[pos] == '_')) pos++;
      return;
    }
    while (pos < len && (digit(src[pos]) || src[pos] == '_')) pos++;
    if (at(pos) == '.' && digit(at(pos + 1)))
    {
      pos++;
      while (pos < len && (digit(src[pos]) || src[pos] == '_')) pos++;
    }
    if (at(pos) == 'e' || at(pos) == 'E')
    {
      int next = pos + 1;
      if (at(next) == '+' || at(next) == '-') next++;
      if (digit(at(next)))
      {
        pos = next;
        while (pos < len && digit(src[pos])) pos++;
      }
    }
  }

  int readString(unsigned char quote)
  {
    while (true)
    {
      if (pos >= len) return LEX_UNTERMINATED_STRING;
      unsigned char c = src[pos];
      if (c == '\\')
      {
        if (at(pos + 1) == '\n') line++;
        pos += 2;
        continue;
      }
      if (c == '\n') line++;
      if (c == quote)
      {
        pos++;
        return LEX_OK;
      }
      if (c == '$' && at(pos + 1) == '{')
      {
        pos += 2;
        int depth = 1;
        while (depth > 0)
        {
          if (pos >= len) return LEX_UNTERMINATED_STRING;
          unsigned char inner = src[pos];
          if (inner == '\n') line++;
          if (inner == '{') depth++;
          else if (inner == '}') depth--;
          else if (inner == '"' || inner == '\'')
          {
            pos++;
            while (pos < len && src[pos] != inner)
            {
              if (src[pos] == '\\') pos++;
              else if (src[pos] == '\n') line++;
              pos++;
            }
          }
          pos++;
        }
        continue;
      }
      pos++;
    }
  }

  int matchPunct()
  {
    for (int i = 0; PUNCT3[i] != 0; i++)
    {
      if (pos + 3 <= len && memcmp(src + pos, PUNCT3[i], 3) == 0) return 3;
    }
    for (int i = 0; PUNCT2[i] != 0; i++)
    {
      if (pos + 2 <= len && memcmp(src + pos, PUNCT2[i], 2) == 0) return 2;
    }
    return strchr(PUNCT1, src[pos]) != 0 && src[pos] != 0 ? 1 : 0;
  }

  int run(int *errorLine)
  {
    if (at(0) == '#' && at(1) == '!')
    {
      while (pos < len && src[pos] != '\n') pos++;
    }

    while (true)
    {
      int status = skipSpace();
      if (status != LEX_OK)
      {
        *errorLine = line;
        return status;
      }
      if (pos >= len)
      {
        push(TOKEN_EOF, pos, pos, line);
        return LEX_OK;
      }

      unsigned char c = src[pos];
      int start = pos;
      int startLine = line;

      if (identStart(c))
      {
        pos++;
        while (pos < len && (identStart(src[pos]) || digit(src[pos]))) pos++;
        push(TOKEN_IDENT, start, pos, startLine);
        continue;
      }

      if (digit(c))
      {
        readNumber();
        push(TOKEN_NUMBER, start, pos, startLine);
        continue;
      }

      if (c == '"' || c == '\'')
      {
        pos++;
        status = readString(c);
        if (status != LEX_OK)
        {
          *errorLine = startLine;
          return status;
        }
        push(TOKEN_STRING, start + 1, pos - 1, startLine);
        continue;
      }

      int size = matchPunct();
      if (size == 0)
      {
        *errorLine = line;
        return LEX_UNEXPECTED_CHAR;
      }
      pos += size;
      push(TOKEN_PUNCT, start, pos, startLine);
    }
  }
};

static int lex(::String source, ::Array<int> types, ::Array<int> lines, ::Array< ::String> texts, ::Array<int> error)
{
  const char *utf8 = source.raw_ptr() == 0 ? "" : source.utf8_str();
  std::string copy(utf8 == 0 ? "" : utf8);
  Lexer lexer;
  lexer.src = (const unsigned char *)copy.c_str();
  lexer.len = (int)copy.size();
  lexer.pos = 0;
  lexer.line = 1;
  lexer.types = types;
  lexer.lines = lines;
  lexer.texts = texts;
  int errorLine = 0;
  int status = lexer.run(&errorLine);
  if (status != LEX_OK)
  {
    error->push(status);
    error->push(errorLine);
    error->push(lexer.pos < lexer.len ? (int)lexer.src[lexer.pos] : 0);
  }
  return status;
}

static int fnv1a(const unsigned char *data, int length)
{
  unsigned int hash = 2166136261u;
  for (int i = 0; i < length; i++)
  {
    hash ^= data[i];
    hash *= 16777619u;
  }
  return (int)hash;
}
}
