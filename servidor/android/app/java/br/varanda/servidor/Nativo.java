package br.varanda.servidor;

/** O servidor em Rust. */
final class Nativo {
    static {
        System.loadLibrary("varanda_servidor");
    }

    private Nativo() {}

    static native String ligar(String dados, String cache, long espaco, String nome);

    /** Diz onde guardar os registros e em que aparelho está. */
    static native void registrar(String dados, String sistema);

    static native void anotar(String texto);

    /** O idioma do aparelho, como `pt-BR`. */
    static native void idioma(String marca);

    /** O texto no idioma do aparelho. As traduções ficam em src/textos.txt. */
    static native String texto(String portugues);

    static String com(String texto, String valor) {
        return texto.replace("{}", valor);
    }

    /** As linhas mais novas, da última para trás. */
    static native String registros();

    static native String relatorio();

    static native void esperar();

    static native void pararVideo();

    /** Lê a resposta do GitHub: a versão nova na primeira linha e as notas nas outras, ou nulo se não houver. */
    static native String novidade(String resposta);

    static native void desligar();
}
