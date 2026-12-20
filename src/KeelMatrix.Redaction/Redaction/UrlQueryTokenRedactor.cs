// Copyright (c) KeelMatrix

using System.Text;

namespace KeelMatrix.Redaction {
    /// <summary>
    /// Masks sensitive URL query parameters like <c>token</c>, <c>access_token</c>, <c>code</c>,
    /// <c>id_token</c>, and <c>auth</c>. Also handles tokens in URL fragments (after <c>#</c>).
    /// </summary>
    /// <remarks>
    /// Detection is case‑insensitive and applies to both query (<c>?</c>/<c>&amp;</c>) and fragment (<c>#</c>) sections.
    /// The original parameter name is preserved; only the value is replaced with <c>***</c>.
    /// Percent‑encoding is not decoded.
    /// </remarks>
    public sealed class UrlQueryTokenRedactor : ITextRedactor {
        private static readonly string[] ParameterNames = { "token", "access_token", "code", "id_token", "auth" };

        /// <inheritdoc />
        public string Redact(string input) {
            if (string.IsNullOrEmpty(input))
                return string.Empty;

            StringBuilder? output = null;
            int copiedThrough = 0;
            // Each delimiter checks only fixed-length names. A matched value is consumed once in full.
            for (int i = 0; i < input.Length; i++) {
                if (input[i] is not ('?' or '&' or '#'))
                    continue;

                int valueStart = FindValueStart(input, i + 1);
                if (valueStart == input.Length || IsValueTerminator(input[valueStart]))
                    continue;

                int valueEnd = valueStart + 1;
                while (valueEnd < input.Length && !IsValueTerminator(input[valueEnd]))
                    valueEnd++;

                output ??= new StringBuilder();
                _ = output.Append(input, copiedThrough, valueStart - copiedThrough).Append("***");
                copiedThrough = valueEnd;
                i = valueEnd - 1;
            }

            return output is null
                ? input
                : output.Append(input, copiedThrough, input.Length - copiedThrough).ToString();
        }

        private static int FindValueStart(string input, int start) {
            foreach (string name in ParameterNames) {
                if (name.Length >= input.Length - start || input[start + name.Length] != '=')
                    continue;

                int offset = 0;
                while (offset < name.Length && char.ToLowerInvariant(input[start + offset]) == name[offset])
                    offset++;

                if (offset == name.Length)
                    return start + offset + 1;
            }

            return input.Length;
        }

        private static bool IsValueTerminator(char value)
            => value is '&' or '#' || char.IsWhiteSpace(value);
    }
}
