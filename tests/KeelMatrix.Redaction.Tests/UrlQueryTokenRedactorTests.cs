// Copyright (c) KeelMatrix

using FluentAssertions;
using KeelMatrix.Redaction;
using Xunit;

namespace KeelMatrix.Redaction.Tests {
    public class UrlQueryTokenRedactorTests {
        [Fact]
        public void Masks_Common_Token_Params() {
            UrlQueryTokenRedactor r = new();
            const string input = "https://ex.com/cb?code=abc&id_token=xyz&AUTH=Z";
            string red = r.Redact(input);
            _ = red.Should().Contain("code=***").And.Contain("id_token=***").And.Contain("AUTH=***");
            _ = red.Should().NotContain("abc").And.NotContain("xyz").And.NotContain("Z");
        }

        [Fact]
        public void Leaves_Other_Params_Alone() {
            UrlQueryTokenRedactor r = new();
            _ = r.Redact("https://ex.com?tok=1").Should().Be("https://ex.com?tok=1");
        }

        [Fact]
        public void Masks_Tokens_In_Fragment_Section() {
            UrlQueryTokenRedactor r = new();
            const string input = "https://ex.com/cb#access_token=AAA&id_token=BBB&state=123";
            string red = r.Redact(input);
            _ = red.Should().Contain("access_token=***").And.Contain("id_token=***");
            _ = red.Should().NotContain("AAA").And.NotContain("BBB");
            _ = red.Should().Contain("&state=123");
        }

        [Theory]
        [InlineData("?TOKEN=&auth= &code=#id_token=secret", "?TOKEN=&auth= &code=#id_token=***")]
        [InlineData("token=bare ?my_token=keep&ToKEn=abc&code=%20", "token=bare ?my_token=keep&ToKEn=***&code=***")]
        [InlineData("?token=first?auth=second\u00A0#AUTH=third", "?token=***\u00A0#AUTH=***")]
        [InlineData("?token=?code=nested&code=another&id_token=last", "?token=***&code=***&id_token=***")]
        [InlineData("??code=value &&&auth=other", "??code=*** &&&auth=***")]
        public void Preserves_Parameter_Boundaries_And_Name_Spelling(string input, string expected) {
            UrlQueryTokenRedactor r = new();
            _ = r.Redact(input).Should().Be(expected);
        }
    }
}
