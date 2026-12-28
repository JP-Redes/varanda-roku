//! Desenho da janela: formas com GDI+ (bordas suaves) e textos com GDI. As medidas são em pixels lógicos.
use super::win32::*;
use std::collections::HashMap;
use std::ptr::null_mut;

pub const BASE: u32 = 0x111318;
pub const SIDE: u32 = 0x1A1D24;
pub const PANEL: u32 = 0x212328;
pub const BUTTON: u32 = 0x2D2F34;
pub const RAISED: u32 = 0x3A3D44;
pub const EDGE: u32 = 0x4A4D55;
pub const FADED: u32 = 0x6B6E76;
pub const SOFT: u32 = 0xA3A5AB;
pub const CLEAR: u32 = 0xC6C8CC;
pub const WHITE: u32 = 0xFFFFFF;
pub const INK: u32 = 0x0C0D10;
pub const AMBER: u32 = 0xFFB547;
pub const ALERT: u32 = 0xFF9B8A;

#[derive(Clone, Copy, Default, PartialEq, Debug)]
pub struct Rect {
    pub x: f32,
    pub y: f32,
    pub w: f32,
    pub h: f32,
}

impl Rect {
    pub fn new(x: f32, y: f32, w: f32, h: f32) -> Self {
        Self { x, y, w, h }
    }

    pub fn has(&self, x: f32, y: f32) -> bool {
        x >= self.x && x < self.x + self.w && y >= self.y && y < self.y + self.h
    }

    pub fn grown(&self, by: f32) -> Self {
        Self::new(self.x - by, self.y - by, self.w + by * 2.0, self.h + by * 2.0)
    }
}

#[derive(Clone, Copy, PartialEq, Eq, Hash)]
pub enum Face {
    Text,
    Strong,
    /// Outfit, só para o nome e os títulos.
    Title,
}

#[derive(Clone, Copy, PartialEq)]
pub enum Align {
    Left,
    Center,
}

/// Fontes do Varanda, carregadas de dentro do programa.
pub struct Fonts(HashMap<(Face, i32), Handle>);

impl Fonts {
    pub fn load() -> Self {
        for data in [varanda_servidor::server::TEXT_FONT, varanda_servidor::server::STRONG_FONT, varanda_servidor::server::TITLE_FONT] {
            let mut count = 0;
            // SAFETY: `data` vive durante todo o programa.
            unsafe { AddFontMemResourceEx(data.as_ptr().cast(), data.len() as u32, null_mut(), &mut count) };
        }
        Self(HashMap::new())
    }

    /// Ocupa o lugar enquanto a de verdade está em uso.
    pub fn empty() -> Self {
        Self(HashMap::new())
    }

    fn get(&mut self, face: Face, pixels: i32) -> Handle {
        *self.0.entry((face, pixels)).or_insert_with(|| {
            let name = wide(match face {
                Face::Text => "Varanda Texto",
                Face::Strong => "Varanda Forte",
                Face::Title => "Varanda Titulo",
            });
            // SAFETY: `name` é um texto terminado em zero.
            unsafe { CreateFontW(-pixels, 0, 0, 0, 400, 0, 0, 0, 1, 0, 0, 5, 0, name.as_ptr()) }
        })
    }
}

pub fn mix(from: u32, to: u32, share: f32) -> u32 {
    let part = |shift: u32| {
        let (a, b) = ((from >> shift & 255) as f32, (to >> shift & 255) as f32);
        ((a + (b - a) * share).round() as u32) << shift
    };
    part(16) | part(8) | part(0)
}

/// Quanto dura uma volta do logo em espera, em segundos.
pub const DANCE: f32 = 2.6;

/// O logo em espera: quanto ele está virado (1 é o sinal de tocar) e quanto a luz subiu, em centésimos do desenho.
pub fn dance(clock: f32) -> (f32, f32) {
    let t = clock.rem_euclid(DANCE) / DANCE;
    let smooth = |t: f32| {
        let t = t.clamp(0.0, 1.0);
        t * t * (3.0 - 2.0 * t)
    };
    // A luz quica três vezes, cada vez mais baixo, e então o V vira e volta.
    let hop = |from: f32, to: f32, tall: f32| {
        let middle = (t - from) / (to - from) * 2.0 - 1.0;
        if middle.abs() < 1.0 { tall * (1.0 - middle * middle) } else { 0.0 }
    };
    let lift = hop(0.0, 0.2, 28.0) + hop(0.2, 0.3, 7.0) + hop(0.3, 0.35, 1.75);
    (smooth((t - 0.4) / 0.18) - smooth((t - 0.78) / 0.18), lift)
}

/// Uma imagem baixada, já guardada também no tamanho em que aparece.
pub struct Picture {
    image: Handle,
    sized: Handle,
    size: (i32, i32),
}

impl Picture {
    pub fn read(bytes: &[u8]) -> Option<Self> {
        let mut image = null_mut();
        // SAFETY: a memória copiada passa a ser do `stream`, que a solta com a última referência; a imagem guarda a dela.
        unsafe {
            let memory = GlobalAlloc(2, bytes.len());
            let to = GlobalLock(memory);
            if to.is_null() {
                return None;
            }
            std::ptr::copy_nonoverlapping(bytes.as_ptr(), to.cast(), bytes.len());
            GlobalUnlock(memory);
            let mut stream: Handle = null_mut();
            if CreateStreamOnHGlobal(memory, 1, &mut stream) != 0 {
                GlobalFree(memory);
                return None;
            }
            let status = GdipCreateBitmapFromStream(stream, &mut image);
            // IUnknown: a terceira função da tabela é Release.
            let table = *stream.cast::<*const unsafe extern "system" fn(Handle) -> u32>();
            (*table.add(2))(stream);
            (status == 0 && !image.is_null()).then_some(Self { image, sized: null_mut(), size: (0, 0) })
        }
    }

    /// Recorta para preencher `w` por `h`.
    fn fit(&mut self, w: i32, h: i32) -> Handle {
        if self.size == (w, h) {
            return self.sized;
        }
        // SAFETY: cada objeto criado aqui é apagado, menos a imagem pronta, que `drop` apaga.
        unsafe {
            GdipDisposeImage(self.sized);
            (self.sized, self.size) = (null_mut(), (w, h));
            let (mut from_w, mut from_h, mut graphics) = (0, 0, null_mut());
            GdipGetImageWidth(self.image, &mut from_w);
            GdipGetImageHeight(self.image, &mut from_h);
            // 0x26200A: 32 bits com transparência.
            if from_w == 0 || from_h == 0 || GdipCreateBitmapFromScan0(w, h, 0, 0x0026_200A, null_mut(), &mut self.sized) != 0 {
                return null_mut();
            }
            GdipGetImageGraphicsContext(self.sized, &mut graphics);
            GdipSetInterpolationMode(graphics, 7);
            let ratio = (w as f32 / from_w as f32).max(h as f32 / from_h as f32);
            // Um pixel a mais de cada lado: a borda ampliada sairia meio transparente.
            let (wide, tall) = (from_w as f32 * ratio + 2.0, from_h as f32 * ratio + 2.0);
            GdipDrawImageRect(graphics, self.image, (w as f32 - wide) / 2.0, (h as f32 - tall) / 2.0, wide, tall);
            GdipDeleteGraphics(graphics);
        }
        self.sized
    }
}

impl Drop for Picture {
    fn drop(&mut self) {
        // SAFETY: as duas imagens são deste objeto; com ponteiro nulo a chamada só devolve erro.
        unsafe {
            GdipDisposeImage(self.sized);
            GdipDisposeImage(self.image);
        }
    }
}

/// # Safety
/// `path` precisa ser um caminho do GDI+ válido.
unsafe fn corners(path: Handle, x: f32, y: f32, w: f32, h: f32, d: f32) {
    // SAFETY: quem chama garante o caminho.
    unsafe {
        GdipAddPathArc(path, x, y, d, d, 180.0, 90.0);
        GdipAddPathArc(path, x + w - d, y, d, d, 270.0, 90.0);
        GdipAddPathArc(path, x + w - d, y + h - d, d, d, 0.0, 90.0);
        GdipAddPathArc(path, x, y + h - d, d, d, 90.0, 90.0);
        GdipClosePathFigure(path);
    }
}

pub struct Canvas<'a> {
    dc: Handle,
    graphics: Handle,
    scale: f32,
    /// De 0 (invisível) a 1. O fundo é liso, então basta misturar as cores com ele.
    pub fade: f32,
    /// A cor do fundo onde se desenha agora.
    pub back: u32,
    /// Nada sai desta área: a parte que rola não passa por cima das abas.
    pub view: Option<Rect>,
    /// Quanto o que for desenhado desce, para entrar subindo.
    pub lift: f32,
    fonts: &'a mut Fonts,
}

impl<'a> Canvas<'a> {
    pub fn new(dc: Handle, scale: f32, fonts: &'a mut Fonts) -> Self {
        let mut graphics = null_mut();
        // SAFETY: `dc` é válido enquanto a tela é desenhada; se o GDI+ falhar, as chamadas seguintes com ponteiro nulo só devolvem erro.
        unsafe {
            GdipCreateFromHDC(dc, &mut graphics);
            GdipSetSmoothingMode(graphics, 4);
            GdipSetPixelOffsetMode(graphics, 4);
            GdipGraphicsClear(graphics, 0xFF00_0000 | BASE);
            SetBkMode(dc, 1);
        }
        Self { dc, graphics, scale, fade: 1.0, back: BASE, view: None, lift: 0.0, fonts }
    }

    /// Só desenha dentro de `area`, para o que está abrindo não cobrir o vizinho.
    pub fn clip(&self, area: Option<Rect>) {
        // SAFETY: a tela e o contexto são válidos enquanto `self` existe.
        unsafe {
            GdipFlush(self.graphics, 1);
            GdipResetClip(self.graphics);
            SelectClipRgn(self.dc, null_mut());
            let view = self.view.map(|v| self.pixels(Rect { y: v.y - self.lift, ..v }));
            for area in [view, area.map(|a| self.pixels(a))].into_iter().flatten() {
                GdipSetClipRect(self.graphics, area.left as f32, area.top as f32, (area.right - area.left) as f32, (area.bottom - area.top) as f32, 1);
                IntersectClipRect(self.dc, area.left, area.top, area.right, area.bottom);
            }
        }
    }

    fn paint(&self, color: u32, border: Option<f32>, build: impl FnOnce(Handle)) {
        let color = mix(self.back, color, self.fade);
        // SAFETY: cada objeto criado aqui é apagado antes de sair.
        unsafe {
            let (mut path, mut tool) = (null_mut(), null_mut());
            GdipCreatePath(0, &mut path);
            build(path);
            if let Some(width) = border {
                GdipCreatePen1(0xFF00_0000 | color, width * self.scale, 2, &mut tool);
                GdipDrawPath(self.graphics, tool, path);
                GdipDeletePen(tool);
            } else {
                GdipCreateSolidFill(0xFF00_0000 | color, &mut tool);
                GdipFillPath(self.graphics, tool, path);
                GdipDeleteBrush(tool);
            }
            GdipDeletePath(path);
        }
    }

    fn rounded(&self, area: Rect, radius: f32, color: u32, border: Option<f32>) {
        let s = self.scale;
        // Bordas inteiras em pixels da tela, para as linhas ficarem nítidas.
        let (x, y) = ((area.x * s).round(), ((area.y + self.lift) * s).round());
        let (w, h) = (((area.x + area.w) * s).round() - x, ((area.y + self.lift + area.h) * s).round() - y);
        let d = (radius * 2.0 * s).min(w).min(h).max(0.1);
        if w <= 0.0 || h <= 0.0 {
            return;
        }
        // SAFETY: `path` é válido durante a chamada.
        self.paint(color, border, |path| unsafe { corners(path, x, y, w, h, d) });
    }

    /// A imagem preenchendo `area`, com cantos redondos.
    pub fn picture(&self, picture: &mut Picture, area: Rect, radius: f32) {
        let at = self.pixels(area);
        let (w, h) = (at.right - at.left, at.bottom - at.top);
        if w <= 0 || h <= 0 {
            return;
        }
        let sized = picture.fit(w, h);
        let hidden = ((1.0 - self.fade) * 255.0) as u32;
        // SAFETY: cada objeto criado aqui é apagado antes de sair.
        unsafe {
            let (mut path, mut texture, mut cover) = (null_mut(), null_mut(), null_mut());
            GdipCreatePath(0, &mut path);
            corners(path, at.left as f32, at.top as f32, w as f32, h as f32, radius * 2.0 * self.scale);
            if GdipCreateTexture(sized, 0, &mut texture) == 0 {
                GdipTranslateTextureTransform(texture, at.left as f32, at.top as f32, 0);
                GdipFillPath(self.graphics, texture, path);
                GdipDeleteBrush(texture);
            }
            if hidden > 0 {
                GdipCreateSolidFill(hidden << 24 | self.back, &mut cover);
                GdipFillPath(self.graphics, cover, path);
                GdipDeleteBrush(cover);
            }
            GdipDeletePath(path);
        }
    }

    /// Uma TV de `width` de largura, centrada em `x`, com o pé em `y`.
    pub fn tv(&self, x: f32, y: f32, width: f32, color: u32) {
        let line = (width / 20.0).max(1.6);
        self.border(Rect::new(x - width / 2.0, y - width * 0.72, width, width * 0.58), width * 0.07, color, line);
        self.fill(Rect::new(x - width * 0.18, y - line, width * 0.36, line), line / 2.0, color);
    }

    /// Um notebook, nas mesmas medidas.
    pub fn laptop(&self, x: f32, y: f32, width: f32, color: u32) {
        let line = (width / 20.0).max(1.6);
        self.border(Rect::new(x - width * 0.37, y - width * 0.66, width * 0.74, width * 0.5), width * 0.06, color, line);
        self.fill(Rect::new(x - width / 2.0, y - line, width, line), line / 2.0, color);
    }

    pub fn fill(&self, area: Rect, radius: f32, color: u32) {
        self.rounded(area, radius, color, None);
    }

    pub fn border(&self, area: Rect, radius: f32, color: u32, width: f32) {
        self.rounded(area.grown(-width / 2.0), radius - width / 2.0, color, Some(width));
    }

    /// Uma haste de pontas redondas, de `a` a `b`.
    fn bar(&self, a: (f32, f32), b: (f32, f32), width: f32, color: u32) {
        let angle = (b.1 - a.1).atan2(b.0 - a.0).to_degrees();
        // SAFETY: `path` é válido durante a chamada.
        self.paint(color, None, |path| unsafe {
            GdipAddPathArc(path, b.0 - width / 2.0, b.1 - width / 2.0, width, width, angle - 90.0, 180.0);
            GdipAddPathArc(path, a.0 - width / 2.0, a.1 - width / 2.0, width, width, angle + 90.0, 180.0);
            GdipClosePathFigure(path);
        });
    }

    /// O logo com o meio em (`x`, `y`): o V e a luz. O desenho original tem 100 unidades de lado, que aqui viram `size`.
    /// `pose` é a de [`dance`].
    pub fn symbol(&self, x: f32, y: f32, size: f32, pose: (f32, f32), body: u32, lamp: u32) {
        let unit = size / 100.0 * self.scale;
        let (sin, cos) = (-90.0 * pose.0).to_radians().sin_cos();
        // Gira em volta de (50, 52) e põe no lugar o meio do que se vê, (50, 53).
        let place = |px: f32, py: f32| {
            let (dx, dy) = (px - 50.0, py - 52.0);
            (x * self.scale + (dx * cos - dy * sin) * unit, (y + self.lift) * self.scale + (dx * sin + dy * cos - 1.0) * unit)
        };
        for side in [17.0, 83.0] {
            self.bar(place(side, 34.0), place(50.0, 81.0), 17.0 * unit, body);
        }
        let light = place(50.0, 29.0 - pose.1);
        self.bar(light, light, 24.0 * unit, lamp);
    }

    /// O mesmo logo quando algo deu errado: apagado, com a luz caída e vazia.
    pub fn fallen(&self, x: f32, y: f32, size: f32) {
        let unit = size / 100.0;
        for side in [17.0, 83.0] {
            let place = |px: f32, py: f32| ((x + (px - 50.0) * unit) * self.scale, (y + self.lift + (py - 53.0) * unit) * self.scale);
            self.bar(place(side, 34.0), place(50.0, 81.0), 17.0 * unit * self.scale, FADED);
        }
        let r = 12.0 * unit;
        self.border(Rect::new(x + 44.0 * unit - r, y + 25.0 * unit - r, r * 2.0, r * 2.0), r, AMBER, 3.0 * unit);
    }

    fn draw_text(&mut self, text: &str, area: &mut RECT, size: f32, face: Face, color: u32, format: u32) {
        // Uma lista vazia não aponta para memória de verdade, e o DrawTextW lê mesmo assim: o programa cairia.
        if text.is_empty() {
            return;
        }
        let units: Vec<u16> = text.encode_utf16().collect();
        let color = mix(self.back, color, self.fade);
        let font = self.fonts.get(face, (size * self.scale).round() as i32);
        // SAFETY: `units` tem o tamanho informado, e a fonte anterior volta ao lugar.
        unsafe {
            GdipFlush(self.graphics, 1);
            let old = SelectObject(self.dc, font);
            SetTextColor(self.dc, (color & 0xFF) << 16 | color & 0xFF00 | color >> 16 & 0xFF);
            // 0x800: `&` é um caractere comum.
            DrawTextW(self.dc, units.as_ptr(), units.len() as i32, area, format | 0x800);
            SelectObject(self.dc, old);
        }
    }

    pub fn width(&mut self, text: &str, size: f32, face: Face) -> f32 {
        let mut area = RECT::default();
        self.draw_text(text, &mut area, size, face, 0, 0x400 | 0x20);
        area.right as f32 / self.scale
    }

    /// Uma linha, centrada na altura de `area`, com reticências se não couber.
    pub fn line(&mut self, text: &str, area: Rect, size: f32, face: Face, color: u32, align: Align) {
        let mut area = self.pixels(area);
        self.draw_text(text, &mut area, size, face, color, 0x20 | 0x4 | 0x8000 | u32::from(align == Align::Center));
    }

    /// Texto corrido a partir de (`x`, `y`). Devolve a altura usada.
    pub fn block(&mut self, text: &str, x: f32, y: f32, w: f32, size: f32, face: Face, color: u32, align: Align) -> f32 {
        let format = 0x10 | u32::from(align == Align::Center);
        let mut area = self.pixels(Rect::new(x, y, w, 0.0));
        let right = area.right;
        self.draw_text(text, &mut area, size, face, color, format | 0x400);
        let height = area.bottom - area.top;
        area.right = right;
        self.draw_text(text, &mut area, size, face, color, format);
        height as f32 / self.scale
    }

    fn pixels(&self, area: Rect) -> RECT {
        let px = |v: f32| (v * self.scale).round() as i32;
        RECT { left: px(area.x), top: px(area.y + self.lift), right: px(area.x + area.w), bottom: px(area.y + self.lift + area.h) }
    }
}

impl Drop for Canvas<'_> {
    fn drop(&mut self) {
        // SAFETY: criado em `new` e apagado só aqui.
        unsafe { GdipDeleteGraphics(self.graphics) };
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_waiting_logo_ends_where_it_starts() {
        let close = |a: (f32, f32), b: (f32, f32)| (a.0 - b.0).abs() < 0.01 && (a.1 - b.1).abs() < 0.01;
        assert!(close(dance(0.0), (0.0, 0.0)));
        assert!(close(dance(DANCE * 0.1), (0.0, 28.0)));
        assert!(close(dance(DANCE * 0.2), (0.0, 0.0)));
        assert!(close(dance(DANCE * 0.25), (0.0, 7.0)));
        assert!(close(dance(DANCE * 0.7), (1.0, 0.0)));
        assert!(close(dance(DANCE * 0.99), (0.0, 0.0)));
    }

    #[test]
    fn empty_text_is_drawn_as_nothing() {
        // SAFETY: a tela em memória é criada e apagada aqui.
        let dc = unsafe { CreateCompatibleDC(null_mut()) };
        let mut fonts = Fonts::empty();
        let mut canvas = Canvas::new(dc, 1.0, &mut fonts);
        assert_eq!(canvas.width("", 15.0, Face::Text), 0.0);
        canvas.line("", Rect::new(0.0, 0.0, 100.0, 20.0), 15.0, Face::Text, 0, Align::Left);
        assert_eq!(canvas.block("", 0.0, 0.0, 100.0, 15.0, Face::Text, 0, Align::Left), 0.0);
        drop(canvas);
        // SAFETY: `dc` foi criado acima.
        unsafe { DeleteDC(dc) };
    }
}
