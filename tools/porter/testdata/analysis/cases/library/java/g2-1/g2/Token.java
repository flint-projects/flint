package g2;

public sealed interface Token permits Token.Word {
    final class Word implements Token {
    }
}
