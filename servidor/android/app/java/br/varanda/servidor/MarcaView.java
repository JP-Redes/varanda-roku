package br.varanda.servidor;

import android.animation.ArgbEvaluator;
import android.animation.ObjectAnimator;
import android.animation.ValueAnimator;
import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.Path;
import android.view.View;
import android.view.animation.DecelerateInterpolator;
import android.view.animation.LinearInterpolator;

/** O logo: apagado com o servidor desligado, aceso com ele ligado e em movimento enquanto se espera. */
final class MarcaView extends View {
    static final int DURACAO = 700;
    private static final int VOLTA = 2600;
    private final Paint traco = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint luz = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final ArgbEvaluator cores = new ArgbEvaluator();
    private final Path forma = new Path();
    private final float altura;
    private float brilho;
    private float volta;
    private ObjectAnimator animacao;
    private ObjectAnimator espera;

    /** altura: a do logo parado, em pixels. A área precisa ser maior que ele para a luz quicar sem ser cortada. */
    MarcaView(Context contexto, boolean acesa, float altura) {
        super(contexto);
        this.altura = altura;
        brilho = acesa ? 1 : 0;
        traco.setStyle(Paint.Style.STROKE);
        traco.setStrokeWidth(17);
        traco.setStrokeCap(Paint.Cap.ROUND);
        traco.setStrokeJoin(Paint.Join.ROUND);
        forma.moveTo(17, 34);
        forma.lineTo(50, 81);
        forma.lineTo(83, 34);
        setImportantForAccessibility(IMPORTANT_FOR_ACCESSIBILITY_NO);
    }

    /** Com as animações do Android desligadas, a mudança é imediata. */
    void acender(boolean acesa) {
        if (animacao != null) animacao.cancel();
        animacao = ObjectAnimator.ofFloat(this, "brilho", acesa ? 1f : 0f);
        animacao.setDuration(acesa ? DURACAO : DURACAO * 6 / 10);
        animacao.setInterpolator(new DecelerateInterpolator());
        animacao.start();
    }

    void esperar(boolean esperando) {
        if (esperando == (espera != null)) return;
        if (!esperando) {
            espera.cancel();
            espera = null;
            setVolta(0);
            return;
        }
        espera = ObjectAnimator.ofFloat(this, "volta", 0f, 1f);
        espera.setDuration(VOLTA);
        espera.setInterpolator(new LinearInterpolator());
        espera.setRepeatCount(ValueAnimator.INFINITE);
        espera.start();
    }

    @Override
    protected void onDetachedFromWindow() {
        esperar(false);
        super.onDetachedFromWindow();
    }

    public float getBrilho() {
        return brilho;
    }

    public void setBrilho(float valor) {
        brilho = valor;
        invalidate();
    }

    public float getVolta() {
        return volta;
    }

    public void setVolta(float valor) {
        volta = valor;
        invalidate();
    }

    private float suave(float de, float ate) {
        float t = Math.max(0, Math.min(1, (volta - de) / (ate - de)));
        return t * t * (3 - 2 * t);
    }

    /** Um quique da luz entre dois momentos da volta. */
    private float pulo(float de, float ate, float alto) {
        float meio = (volta - de) / (ate - de) * 2 - 1;
        return Math.abs(meio) < 1 ? alto * (1 - meio * meio) : 0;
    }

    @Override
    protected void onDraw(Canvas tela) {
        // O desenho original tem 100 unidades; o que se vê vai de 8 a 92 na largura e de 16,5 a 90 na altura.
        float unidade = Math.min(getWidth() / 84f, altura / 73.5f);
        // No alto do pulo a luz chega a 64,25 unidades do centro.
        if (espera != null || volta > 0) unidade = Math.min(unidade, getHeight() / 2f / 66);
        tela.save();
        tela.translate(getWidth() / 2f, getHeight() / 2f);
        tela.scale(unidade, unidade);
        tela.translate(-50, -53.25f);
        // A luz quica três vezes; depois o V vira o sinal de tocar e volta.
        tela.rotate(-90 * (suave(.4f, .58f) - suave(.78f, .96f)), 50, 52);
        traco.setColor((Integer) cores.evaluate(brilho, 0xFF6B6E76, 0xFFFFFFFF));
        luz.setColor((Integer) cores.evaluate(brilho, 0xFF4A4D55, 0xFFFFB547));
        tela.drawPath(forma, traco);
        tela.drawCircle(50, 29 - pulo(0, .2f, 28) - pulo(.2f, .3f, 7) - pulo(.3f, .35f, 1.75f), 12, luz);
        tela.restore();
    }
}
