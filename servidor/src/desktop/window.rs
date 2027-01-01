//! A janela. Cada desenho também anota onde ficou cada botão, então o que se vê é o que responde ao clique.
use super::paint::*;
use super::win32::*;
use super::{class_name, setup, Launch, QUIT, SHOW};
use std::cell::RefCell;
use std::collections::{HashMap, VecDeque};
use std::net::IpAddr;
use std::ptr::{null, null_mut};
use std::sync::mpsc::{channel, Receiver, Sender};
use std::sync::Arc;
use std::thread;
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};
use varanda_servidor::journal;
use varanda_servidor::lang::{decimal, fill, txt};
use varanda_servidor::server::{Link, Server, View};
use varanda_servidor::services::{self, Desk, Door, GUIDES, TV_STEP};
use varanda_servidor::session::Stats;
use varanda_servidor::update::{self, News};

const WAKE: u32 = 0x8001;
const TRAY: u32 = 0x8002;
const ASK: u32 = 0x8005;
const REFRESH: usize = 1;
const FRAMES: usize = 2;
const ASSET: &str = "varanda-servidor-instalador.exe";
const DOWNLOAD: &str = "https://github.com/JP-Redes/varanda-roku/releases/latest/download/varanda-servidor-instalador.exe";
const MOTION_FILE: &str = "animacoes.txt";
fn share_note() -> &'static str {
    txt("Desligado, este computador só baixa. Ligado, também envia partes do vídeo a outras pessoas, e alguns torrents ficam mais rápidos.")
}

/// O nome que mais de uma TV da lista usa. Quem o diz é a própria TV: outro aparelho pode copiar, e só o IP diferencia.
fn twin<'a>(names: impl Iterator<Item = &'a str>) -> Option<&'a str> {
    let mut seen = std::collections::HashSet::new();
    names.into_iter().find(|name| !seen.insert(name.trim().to_lowercase()))
}

fn twin_note(name: &str) -> String {
    fill("Há mais de uma TV com o nome {}. Confira o IP: na TV, ele fica em Configurações, Rede, Sobre.", &[name])
}

const OPENING: f32 = 0.7;
const CHECK_EVERY: Duration = Duration::from_secs(12 * 3600);
/// Quantas medidas de velocidade cabem no gráfico, uma a cada meio segundo.
const SPEEDS: usize = 60;
const THREE_DAYS: u64 = 3 * 86400;

/// O que a coluna da direita mostra.
#[derive(Clone, Copy, PartialEq, Debug)]
enum Page {
    Home,
    Services,
    Settings,
    Logs,
}

#[derive(Clone, PartialEq, Debug)]
enum Action {
    Start,
    Stop,
    Search,
    Connect(IpAddr, String),
    Forget(IpAddr),
    Share,
    Motion,
    CloseVideo,
    Manual,
    Field,
    ConnectTyped,
    Open(Page),
    Guide(usize),
    Site(usize),
    Enter(IpAddr, String),
    /// A caixa em foco no guia aberto.
    Entry(usize),
    /// Troca entre o link e as caixas do provedor.
    Way(bool),
    SendEntry(usize),
    Approve(String),
    Copy(String),
    Download,
    Later,
    Ignore,
    Check,
    Export,
    Send,
    Install,
    OnDesktop,
    Portable,
    /// O mesmo painel do celular, para quem usa leitor de tela ou prefere o navegador.
    Browser,
}

enum Event {
    Started(Result<Arc<Server>, String>),
    Offered(String, bool),
    Entered(String, bool),
    Sent(usize, bool),
    Checked { news: Option<News>, answered: bool, asked: bool },
    Installed(Result<(), String>),
    Exported(Result<String, String>),
    Art(String, Option<Vec<u8>>),
    Done,
}

#[derive(Clone, Copy, PartialEq)]
enum Phase {
    Setup,
    Installing,
    Off,
    Starting,
    On,
}

#[derive(Clone, Copy, PartialEq)]
enum Look {
    Filled,
    Outline,
    Plain,
}

/// O que precisa acontecer depois de soltar o estado, porque o Windows chama a janela de volta no meio.
enum After {
    Nothing,
    Menu,
    Close,
    Hide,
    Ask,
}

struct App {
    hwnd: Handle,
    /// Ação que interrompe o vídeo, à espera do sim da pessoa.
    asking: Option<Action>,
    /// Abrir o painel no navegador assim que o servidor ligar.
    browse: bool,
    launch: Launch,
    scale: f32,
    fonts: Fonts,
    phase: Phase,
    server: Option<Arc<Server>>,
    view: View,
    problem: String,
    notice: String,
    /// Endereço da imagem do vídeo, e ela quando chega.
    art: String,
    picture: Option<Picture>,
    /// Os ícones dos serviços, na ordem de `GUIDES`.
    icons: Vec<Option<Picture>>,
    speeds: VecDeque<u64>,
    measured: Instant,
    /// Quanto o logo está aceso, de 0 (desligado) a 1.
    open: f32,
    frame: Instant,
    animate: bool,
    /// Valores a caminho do destino: cor dos botões, chaves, barras, partes que abrem.
    moves: HashMap<String, f32>,
    painted: Instant,
    /// Segundos do quadro atual, desde a troca de tela e desde que a janela abriu.
    dt: f32,
    since: f32,
    /// O mesmo, para a coluna da esquerda: trocar de aba não mexe nela.
    settled: f32,
    clock: f32,
    moving: bool,
    ticking: bool,
    page: Page,
    /// Onde acaba a coluna da esquerda e onde começa o que rola na direita.
    side: f32,
    top: f32,
    export_note: String,
    /// Em Serviços, o guia aberto e o texto no campo dele.
    desk: Arc<Desk>,
    guide: Option<usize>,
    /// Guia e código que a tela já rolou para mostrar.
    shown_guide: String,
    entry: [String; 3],
    login_way: bool,
    /// Serviço enviado por último: o aviso da TV aparece nele.
    sent: Option<usize>,
    desk_note: String,
    manual: bool,
    /// Altura da parte de digitar o IP, medida no último desenho.
    manual_height: f32,
    typed: String,
    on_desktop: bool,
    installed: Option<String>,
    news: Option<News>,
    update_note: &'static str,
    checked: Option<Instant>,
    told_hidden: bool,
    hits: Vec<(Rect, Action)>,
    hover: Option<Action>,
    pressed: Option<Action>,
    focus: Option<Action>,
    keyboard: bool,
    scroll: f32,
    content: f32,
    height: f32,
    events: (Sender<Event>, Receiver<Event>),
}

thread_local! {
    static APP: RefCell<Option<App>> = const { RefCell::new(None) };
}

pub fn run(launch: Launch) {
    // SAFETY: chamadas comuns de criação de janela, com textos terminados em zero que vivem até o fim da função.
    unsafe {
        SetProcessDpiAwarenessContext(-4);
        let mut token = 0;
        GdiplusStartup(&mut token, &GdiplusStartupInput { version: 1, debug: null_mut(), no_thread: 0, no_codecs: 0 }, null_mut());
        let instance = GetModuleHandleW(null());
        let class = wide(if launch.setup { "VarandaServidorInstalador".into() } else { class_name(launch.port) });
        let title = wide(setup::NAME);
        let info = WNDCLASSEXW {
            size: size_of::<WNDCLASSEXW>() as u32,
            style: 0,
            proc: handle,
            class_extra: 0,
            window_extra: 0,
            instance,
            icon: icon(32),
            cursor: null_mut(),
            background: null_mut(),
            menu: null(),
            name: class.as_ptr(),
            small_icon: icon(16),
        };
        RegisterClassExW(&info);
        let scale = GetDpiForSystem() as f32 / 96.0;
        let (w, h) = ((916.0 * scale) as i32, (660.0 * scale) as i32);
        let (w, h) = (w.min(GetSystemMetrics(0) * 19 / 20), h.min(GetSystemMetrics(1) * 9 / 10));
        let (x, y) = ((GetSystemMetrics(0) - w) / 2, (GetSystemMetrics(1) - h) / 2);
        let hwnd = CreateWindowExW(0, class.as_ptr(), title.as_ptr(), 0x00CF_0000, x, y, w, h, null_mut(), null_mut(), instance, null_mut());
        let dark = 1u32;
        DwmSetWindowAttribute(hwnd, 20, (&raw const dark).cast(), 4);
        let bar = 0x0018_1311u32;
        DwmSetWindowAttribute(hwnd, 35, (&raw const bar).cast(), 4);
        let mut animations = 1i32;
        SystemParametersInfoW(0x1042, 0, (&raw mut animations).cast(), 0);
        let setup = launch.setup;
        let chosen = std::fs::read_to_string(launch.data.join(MOTION_FILE));
        let app = App {
            hwnd,
            launch,
            scale: GetDpiForWindow(hwnd) as f32 / 96.0,
            fonts: Fonts::load(),
            phase: if setup { Phase::Setup } else { Phase::Off },
            server: None,
            asking: None,
            browse: false,
            view: View::default(),
            problem: String::new(),
            notice: String::new(),
            art: String::new(),
            picture: None,
            icons: Vec::new(),
            speeds: VecDeque::new(),
            measured: Instant::now(),
            open: 0.0,
            frame: Instant::now(),
            // Segue o Windows, a menos que a pessoa tenha escolhido no programa.
            animate: match chosen.as_deref().map(str::trim) {
                Ok("sim") => true,
                Ok("nao") => false,
                _ => animations != 0,
            },
            moves: HashMap::new(),
            painted: Instant::now(),
            dt: 0.0,
            since: 0.0,
            settled: 0.0,
            clock: 0.0,
            moving: false,
            ticking: false,
            page: Page::Home,
            side: 0.0,
            top: 0.0,
            export_note: String::new(),
            desk: Desk::new(&std::env::var("COMPUTERNAME").unwrap_or_else(|_| txt("Computador").into())),
            guide: None,
            shown_guide: String::new(),
            entry: Default::default(),
            login_way: false,
            sent: None,
            desk_note: String::new(),
            manual: false,
            manual_height: 0.0,
            typed: String::new(),
            on_desktop: true,
            installed: setup::installed(),
            news: None,
            update_note: "",
            checked: None,
            told_hidden: false,
            hits: Vec::new(),
            hover: None,
            pressed: None,
            focus: None,
            keyboard: false,
            scroll: 0.0,
            content: 0.0,
            height: 0.0,
            events: channel(),
        };
        APP.with(|slot| *slot.borrow_mut() = Some(app));
        with(|app| {
            if setup {
                app.animate_from_now();
            } else {
                app.tray(0, None);
                app.animate_from_now();
                app.check(false);
            }
        });
        SetTimer(hwnd, REFRESH, 500, null_mut());
        ShowWindow(hwnd, 5);
        let mut message = MSG { hwnd: null_mut(), message: 0, wparam: 0, lparam: 0, time: 0, point: POINT::default() };
        while GetMessageW(&mut message, null_mut(), 0, 0) > 0 {
            TranslateMessage(&message);
            DispatchMessageW(&message);
        }
        APP.with(|slot| slot.borrow_mut().take());
    }
}

fn with<T>(action: impl FnOnce(&mut App) -> T) -> Option<T> {
    APP.with(|slot| slot.try_borrow_mut().ok()?.as_mut().map(action))
}

fn icon(size: i32) -> Handle {
    // SAFETY: o recurso 1 é o ícone do programa; sem ele, usa o padrão do Windows.
    unsafe {
        let own = LoadImageW(GetModuleHandleW(null()), std::ptr::without_provenance(1), 1, size, size, 0);
        if own.is_null() { LoadIconW(null_mut(), 32512 as *const u16) } else { own }
    }
}

/// Salva o relatório em Downloads e mostra o arquivo na pasta. Com `send`, abre também um e-mail pronto:
/// o Windows não deixa anexar por endereço, então o texto diz qual arquivo anexar.
fn export(server: Option<&Server>, send: bool) -> Result<String, String> {
    let folder = setup::known(&setup::DOWNLOADS).ok_or(txt("a pasta Downloads não foi encontrada"))?;
    let name = journal::report_name();
    let path = folder.join(&name);
    let state = server.map_or_else(|| "Servidor desligado".into(), Server::summary);
    // Com a marca de UTF-8 e quebras do Windows, abre certo em qualquer editor.
    let text = format!("\u{feff}{}", journal::report(&state)).replace('\n', "\r\n");
    std::fs::write(&path, text).map_err(|e| e.to_string())?;
    launch(explorer(), &format!("/select,\"{}\"", path.display()));
    if !send {
        return Ok(txt("Salvo na pasta Downloads.").into());
    }
    let body = format!("{}\r\n\r\n\r\n\r\n{}", txt("O que aconteceu:"), fill("Anexe o arquivo {}, que está na pasta Downloads.", &[&name]));
    let mail = format!("mailto:{}?subject={}&body={}", journal::SUPPORT, varanda_servidor::http::escape(txt("Relatório do Varanda Servidor")), varanda_servidor::http::escape(&body));
    // Sem programa de e-mail, a pessoa ainda tem o arquivo e o endereço.
    launch(mail, "");
    Ok(fill("Anexe ao e-mail o arquivo que está em Downloads. Se o e-mail não abriu, envie para {}.", &[journal::SUPPORT]))
}

/// O Explorer do próprio Windows: só pelo nome, um arquivo ao lado do programa poderia tomar o lugar dele.
fn explorer() -> String {
    format!(r"{}\explorer.exe", std::env::var("SystemRoot").unwrap_or_else(|_| r"C:\Windows".into()))
}

/// O maior fim de `text` que cabe, achado em poucas medidas: medir custa caro em textos longos.
fn tail_that_fits(text: &str, mut fits: impl FnMut(&str) -> bool) -> &str {
    if fits(text) {
        return text;
    }
    let cuts: Vec<usize> = text.char_indices().map(|(at, _)| at).skip(1).chain([text.len()]).collect();
    let (mut low, mut high) = (0, cuts.len() - 1);
    while low < high {
        let middle = usize::midpoint(low, high);
        if fits(&text[cuts[middle]..]) {
            high = middle;
        } else {
            low = middle + 1;
        }
    }
    &text[cuts[low]..]
}

fn smooth(t: f32) -> f32 {
    let t = t.clamp(0.0, 1.0);
    t * t * (3.0 - 2.0 * t)
}

fn now() -> u64 {
    SystemTime::now().duration_since(UNIX_EPOCH).map_or(0, |d| d.as_secs())
}

unsafe extern "system" fn handle(hwnd: Handle, message: u32, wparam: usize, lparam: isize) -> isize {
    let (x, y) = (f32::from(lparam as i16), f32::from((lparam >> 16) as i16));
    let mut after = After::Nothing;
    let mut done = true;
    // SAFETY: argumentos vindos do Windows, com o significado que cada mensagem documenta.
    unsafe {
        match message {
            0x000F => {
                let mut paint = PAINTSTRUCT { dc: null_mut(), erase: 0, area: RECT::default(), reserved: [0; 10] };
                let dc = BeginPaint(hwnd, &mut paint);
                with(|app| app.paint(dc));
                EndPaint(hwnd, &paint);
            }
            0x0014 => return 1,
            0x0113 => {
                with(|app| if wparam == FRAMES { app.step() } else { app.refresh() });
            }
            WAKE => {
                if with(App::receive) == Some(true) {
                    after = After::Close;
                }
            }
            0x0200 => {
                with(|app| app.moved(x, y));
            }
            0x02A3 => {
                with(|app| app.set_hover(None));
            }
            0x0201 => {
                SetCapture(hwnd);
                with(|app| app.press(x, y));
            }
            0x0202 => {
                ReleaseCapture();
                if with(|app| app.release(x, y)) == Some(true) {
                    after = After::Close;
                }
            }
            0x020A => {
                let turn = f32::from((wparam >> 16) as i16) / 120.0;
                with(|app| app.scroll_by(-turn * 70.0));
            }
            0x0020 if lparam & 0xFFFF == 1 => {
                let kind = match with(|app| app.hover.clone()).flatten() {
                    Some(Action::Field | Action::Entry(_)) => 32513,
                    Some(_) => 32649,
                    None => 32512,
                };
                SetCursor(LoadCursorW(null_mut(), kind as *const u16));
                return 1;
            }
            0x0100 => {
                if with(|app| app.key(wparam)) == Some(true) {
                    after = After::Close;
                }
            }
            0x0102 => {
                with(|app| app.character(wparam as u32));
            }
            0x0024 => {
                let info = &mut *(lparam as *mut MINMAXINFO);
                let scale = GetDpiForWindow(hwnd).max(96) as f32 / 96.0;
                info.min_track = POINT { x: (760.0 * scale) as i32, y: (520.0 * scale) as i32 };
            }
            0x0005 => {
                InvalidateRect(hwnd, null(), 0);
            }
            0x02E0 => {
                let area = *(lparam as *const RECT);
                with(|app| app.scale = (wparam & 0xFFFF) as f32 / 96.0);
                SetWindowPos(hwnd, null_mut(), area.left, area.top, area.right - area.left, area.bottom - area.top, 0x14);
            }
            TRAY => match lparam as u32 & 0xFFFF {
                0x0202 | 0x0405 => show(hwnd),
                0x0205 => after = After::Menu,
                _ => {}
            },
            ASK => after = After::Ask,
            SHOW => show(hwnd),
            QUIT => after = After::Close,
            0x0010 => after = if with(App::hides_on_close) == Some(true) { After::Hide } else { After::Close },
            0x0016 if wparam != 0 => {
                with(App::shut);
            }
            0x0002 => PostQuitMessage(0),
            // O Explorer reiniciou: o ícone perto do relógio precisa voltar.
            other if other >= 0xC000 && other == RegisterWindowMessageW(wide("TaskbarCreated").as_ptr()) => {
                with(|app| app.tray(0, None));
            }
            _ => done = false,
        }
        match after {
            After::Nothing => {}
            After::Hide => {
                ShowWindow(hwnd, 0);
            }
            After::Close => close(hwnd),
            After::Menu => menu(hwnd),
            After::Ask => confirm(hwnd),
        }
        if done { 0 } else { DefWindowProcW(hwnd, message, wparam, lparam) }
    }
}

fn show(hwnd: Handle) {
    // SAFETY: `hwnd` é a janela deste programa.
    unsafe {
        ShowWindow(hwnd, if IsIconic(hwnd) != 0 { 9 } else { 5 });
        SetForegroundWindow(hwnd);
    }
    with(App::refresh);
}

fn close(hwnd: Handle) {
    with(|app| {
        app.shut();
        app.tray(2, None);
    });
    // SAFETY: `hwnd` é a janela deste programa.
    unsafe { DestroyWindow(hwnd) };
}

/// Pergunta antes de interromper o vídeo. Fora do estado, porque a caixa de mensagem chama a janela de volta.
fn confirm(hwnd: Handle) {
    let Some(action) = with(|app| app.asking.take()).flatten() else { return };
    let text = match action {
        Action::Stop => txt("Desligar o servidor? O vídeo que está aberto para na TV."),
        _ => txt("Parar o vídeo? Ele para na TV, e o que já foi baixado é apagado deste computador."),
    };
    if super::ask_over(hwnd, text) {
        with(|app| app.interrupt(&action));
    }
}

fn menu(hwnd: Handle) {
    let on = with(|app| app.phase == Phase::On).unwrap_or(false);
    // SAFETY: o menu é criado e destruído aqui, com textos que vivem durante as chamadas.
    let chosen = unsafe {
        let menu = CreatePopupMenu();
        for (id, text) in [(1, txt("Abrir")), (2, if on { txt("Desligar o servidor") } else { txt("Ligar o servidor") }), (4, txt("Abrir no navegador")), (3, txt("Sair"))] {
            AppendMenuW(menu, 0, id, wide(text).as_ptr());
        }
        let mut at = POINT::default();
        GetCursorPos(&mut at);
        // Sem o foco, o menu não fecha ao clicar fora.
        SetForegroundWindow(hwnd);
        let chosen = TrackPopupMenu(menu, 0x100 | 0x20, at.x, at.y, 0, hwnd, null());
        DestroyMenu(menu);
        chosen
    };
    match chosen {
        1 => show(hwnd),
        2 => {
            with(|app| app.act(if on { Action::Stop } else { Action::Start }));
        }
        3 => {
            let playing = with(|app| app.playing()).unwrap_or(false);
            if !playing || super::ask_over(hwnd, txt("Sair do Varanda Servidor? O vídeo que está aberto para na TV.")) {
                close(hwnd);
            }
        }
        4 => {
            with(|app| app.act(Action::Browser));
        }
        _ => {}
    }
}

impl App {
    // ---- trabalho em segundo plano ----

    fn work(&self, job: impl FnOnce() -> Event + Send + 'static) {
        let (sender, hwnd) = (self.events.0.clone(), self.hwnd as usize);
        thread::spawn(move || {
            let _ = sender.send(job());
            // SAFETY: se a janela já não existe, a chamada só devolve erro.
            unsafe { PostMessageW(hwnd as Handle, WAKE, 0, 0) };
        });
    }

    fn start(&mut self) {
        if !matches!(self.phase, Phase::Off) {
            return;
        }
        self.phase = Phase::Starting;
        self.problem.clear();
        self.notice.clear();
        self.animate_from_now();
        let (start, port) = (Arc::clone(&self.launch.start), self.launch.port);
        self.work(move || {
            // Logo depois de desligar, a porta pode levar um instante para ficar livre.
            let mut result = start();
            for _ in 0..5 {
                if result.is_ok() {
                    break;
                }
                thread::sleep(Duration::from_millis(200));
                result = start();
            }
            Event::Started(result.map_err(|e| match e.raw_os_error() {
                Some(10048 | 10013) => fill("Outro programa já usa a porta {}. Se for uma cópia antiga do Varanda Servidor, feche-a e tente de novo.", &[&port.to_string()]),
                _ => fill("O Windows respondeu: {}", &[&e.to_string()]),
            }))
        });
    }

    fn stop(&mut self) {
        self.go(Phase::Off);
        self.view = View::default();
        // O botão Desligar sumiu: o teclado segue no que tomou o lugar dele.
        self.focus = Some(Action::Start);
        self.scroll = 0.0;
        self.manual = false;
        self.moves.clear();
        if let Some(server) = self.server.take() {
            self.work(move || {
                server.stop();
                Event::Done
            });
        }
        self.tray(1, None);
    }

    /// Há um vídeo aberto que a TV pode estar tocando?
    fn playing(&self) -> bool {
        self.server.as_ref().is_some_and(|server| server.view().video.is_some_and(|video| video.error.is_none()))
    }

    /// O que `Stop` e `CloseVideo` fazem depois do sim.
    fn interrupt(&mut self, action: &Action) {
        if *action == Action::Stop {
            self.stop();
        } else if let Some(server) = self.server.clone() {
            self.work(move || {
                server.close_video();
                Event::Done
            });
        }
        self.refresh();
    }

    /// Desliga antes de sair, esperando o vídeo ser apagado.
    fn shut(&mut self) {
        if let Some(server) = self.server.take() {
            server.stop();
        }
    }

    fn check(&mut self, asked: bool) {
        self.checked = Some(Instant::now());
        if asked {
            self.update_note = txt("Procurando");
        }
        self.work(move || {
            // Só nas compilações de teste: um arquivo no lugar da resposta do GitHub.
            let fake = if cfg!(debug_assertions) { std::env::var_os("VARANDA_RESPOSTA") } else { None };
            let answer = match fake {
                Some(file) => std::fs::read_to_string(file).ok(),
                None => fetch(update::HOST, update::PATH, update::AGENT),
            };
            Event::Checked { news: answer.as_deref().and_then(|text| update::read(text, update::CURRENT, ASSET)), answered: answer.is_some(), asked }
        });
    }

    /// A pessoa pediu para adiar ou ignorar esta versão?
    fn silenced(&self, version: &str) -> bool {
        let text = std::fs::read_to_string(self.launch.data.join("atualizacao.txt")).unwrap_or_default();
        match text.trim().split_once(' ') {
            Some(("ignorar", ignored)) => ignored == version,
            Some(("adiar", until)) => until.parse().is_ok_and(|t: u64| now() < t),
            _ => false,
        }
    }

    fn silence(&mut self, choice: &str) {
        self.news = None;
        let _ = std::fs::create_dir_all(&self.launch.data);
        let _ = std::fs::write(self.launch.data.join("atualizacao.txt"), choice);
    }

    /// Recebe o resultado dos trabalhos. Devolve se o programa deve fechar.
    fn receive(&mut self) -> bool {
        let mut finished = false;
        while let Ok(event) = self.events.1.try_recv() {
            match event {
                Event::Started(Ok(server)) => {
                    self.view = server.view();
                    if std::mem::take(&mut self.browse) {
                        launch(server.panel(), "");
                    }
                    self.server = Some(server);
                    self.tray(1, None);
                    self.animate_from_now();
                }
                Event::Started(Err(problem)) => {
                    self.go(Phase::Off);
                    self.browse = false;
                    self.problem = problem;
                }
                Event::Offered(name, true) => self.notice = fill("Confirme na tela da {}.", &[&name]),
                Event::Offered(name, false) => self.notice = fill("{} não respondeu. Deixe a tela Torrents do Varanda aberta e tente de novo.", &[&name]),
                Event::Entered(name, answered) => {
                    self.desk_note = if answered { String::new() } else { fill("{} não respondeu. Na TV, abra Ajustes e depois Serviços.", &[&name]) };
                }
                Event::Sent(at, received) => {
                    self.desk_note.clear();
                    if received && self.guide == Some(at) {
                        self.entry = Default::default();
                    } else if !received {
                        self.desk_note = txt("A TV não recebeu. Deixe a tela Serviços aberta nela e tente de novo.").into();
                    }
                }
                Event::Checked { news, answered, asked } => {
                    self.update_note = match (&news, answered) {
                        _ if !asked => "",
                        (Some(_), _) => "",
                        (None, true) => txt("Você já tem a versão mais nova."),
                        (None, false) => txt("Sem resposta agora. Tente mais tarde."),
                    };
                    if let Some(news) = news.filter(|n| asked || !self.silenced(&n.version)) {
                        if !self.visible() {
                            self.tray(1, Some((&fill("Versão {} disponível", &[&news.version]), txt("Clique para ver o que mudou."))));
                        }
                        self.news = Some(news);
                        if asked {
                            self.page = Page::Home;
                        }
                        if self.page == Page::Home {
                            self.scroll = 0.0;
                        }
                    }
                }
                Event::Installed(Ok(())) => finished = setup::program().is_some_and(|p| launch(p, "")),
                Event::Installed(Err(problem)) => {
                    self.phase = Phase::Setup;
                    self.problem = fill("Não foi possível instalar: {}", &[&problem.to_string()]);
                }
                Event::Exported(Ok(note)) => self.export_note = note,
                Event::Exported(Err(problem)) => self.export_note = fill("Não foi possível salvar: {}", &[&problem]),
                // A resposta pode ser de um vídeo que já fechou.
                Event::Art(url, bytes) => {
                    if url == self.art {
                        self.picture = bytes.as_deref().and_then(Picture::read);
                    }
                }
                Event::Done => {}
            }
        }
        self.refresh();
        finished
    }

    fn visible(&self) -> bool {
        // SAFETY: `hwnd` é a janela deste programa.
        unsafe { IsWindowVisible(self.hwnd) != 0 && IsIconic(self.hwnd) == 0 }
    }

    fn refresh(&mut self) {
        if self.launch.setup {
            return self.redraw();
        }
        if self.checked.is_some_and(|t| t.elapsed() > CHECK_EVERY) {
            self.check(false);
        }
        // Também com a janela escondida: o ícone perto do relógio não pode dizer que está ligado.
        if self.server.as_ref().is_some_and(|server| server.is_stopped()) {
            self.stop();
        }
        if !self.visible() {
            return;
        }
        if self.page == Page::Services {
            self.desk.poke();
        }
        if let Some(server) = &self.server {
            self.view = server.view();
        }
        self.follow_video();
        let connected = |(tv, link): &(varanda_servidor::roku::Tv, Link)| *link == Link::Connected && self.notice.contains(&tv.name);
        if self.view.tvs.iter().any(connected) {
            self.notice.clear();
        }
        self.redraw();
    }

    /// Busca a imagem do vídeo novo e anota a velocidade.
    fn follow_video(&mut self) {
        let (art, speed) = self.view.video.as_ref().map_or((String::new(), None), |v| (v.art.clone(), Some(v.speed)));
        if art != self.art {
            self.art.clone_from(&art);
            self.picture = None;
            if let Some((host, path)) = art.strip_prefix("https://").and_then(|rest| rest.split_once('/')) {
                let (host, path) = (host.to_string(), format!("/{path}"));
                self.work(move || Event::Art(art, download(&host, &path, update::AGENT)));
            }
        }
        match speed {
            None => self.speeds.clear(),
            Some(speed) if self.measured.elapsed() > Duration::from_millis(400) || self.speeds.is_empty() => {
                // Com a janela escondida ninguém mede: o que havia antes não emenda com o agora.
                if self.measured.elapsed() > Duration::from_secs(3) {
                    self.speeds.clear();
                }
                self.measured = Instant::now();
                self.speeds.push_back(speed);
                if self.speeds.len() > SPEEDS {
                    self.speeds.pop_front();
                }
            }
            Some(_) => {}
        }
    }

    fn redraw(&self) {
        // SAFETY: `hwnd` é a janela deste programa.
        unsafe { InvalidateRect(self.hwnd, null(), 0) };
    }

    /// Troca de tela, com a entrada animada.
    fn go(&mut self, phase: Phase) {
        self.phase = phase;
        (self.since, self.settled) = (0.0, 0.0);
        self.animate_from_now();
    }

    fn animate_from_now(&mut self) {
        self.frame = Instant::now();
        self.ticking = true;
        // SAFETY: `hwnd` é a janela deste programa.
        unsafe { SetTimer(self.hwnd, FRAMES, 15, null_mut()) };
    }

    fn open_target(&self) -> f32 {
        if matches!(self.phase, Phase::Off) { 0.0 } else { 1.0 }
    }

    /// Um quadro da animação do logo. O painel só aparece com ele aceso e o servidor ligado.
    fn step(&mut self) {
        // O limite evita que um quadro atrasado pule a animação inteira.
        let elapsed = self.frame.elapsed().as_secs_f32().min(0.04);
        self.frame = Instant::now();
        let target = self.open_target();
        let change = if self.animate { elapsed / OPENING } else { 1.0 };
        self.open = if target > self.open { (self.open + change).min(target) } else { (self.open - change * 1.6).max(target) };
        if self.open == target {
            if self.phase == Phase::Starting && self.server.is_some() {
                self.go(Phase::On);
            } else if !self.visible() {
                self.rest();
            }
        }
        self.redraw();
    }

    /// Para o relógio dos quadros: sem nada se mexendo, a janela não gasta processador.
    fn rest(&mut self) {
        self.ticking = false;
        // SAFETY: `hwnd` é a janela deste programa.
        unsafe { KillTimer(self.hwnd, FRAMES) };
    }

    /// Leva um valor ao destino aos poucos, freando no fim. Um valor novo começa em `from`.
    fn ease(&mut self, key: &str, target: f32, from: f32) -> f32 {
        if !self.animate {
            self.moves.insert(key.into(), target);
            return target;
        }
        let share = 1.0 - (-self.dt * 15.0).exp();
        let value = self.moves.entry(key.into()).or_insert(from);
        *value += (target - *value) * share;
        if (target - *value).abs() < 0.004 {
            *value = target;
        } else {
            self.moving = true;
        }
        *value
    }

    /// As partes da tela entram uma depois da outra, subindo.
    fn enter(&self, c: &mut Canvas, order: f32) {
        self.enter_from(c, self.since, order);
    }

    fn enter_from(&self, c: &mut Canvas, since: f32, order: f32) {
        let share = if self.animate { smooth((since - 0.1 - order * 0.06) / 0.34) } else { 1.0 };
        c.fade = share;
        c.lift = (1.0 - share) * 16.0;
    }

    /// O logo em movimento, com o meio em (`x`, `y`): algo está sendo esperado.
    fn waiting(&mut self, c: &mut Canvas, x: f32, y: f32, size: f32) {
        let pose = if self.animate { dance(self.clock) } else { (0.0, 0.0) };
        self.moving |= self.animate;
        c.symbol(x, y, size, pose, WHITE, AMBER);
    }

    // ---- perto do relógio ----

    fn tray(&self, message: u32, balloon: Option<(&str, &str)>) {
        if self.launch.setup {
            return;
        }
        let mut data = NOTIFYICONDATAW {
            size: size_of::<NOTIFYICONDATAW>() as u32,
            hwnd: self.hwnd,
            id: 1,
            flags: 1 | 2 | 4,
            message: TRAY,
            icon: icon(if self.scale > 1.2 { 32 } else { 16 }),
            tip: [0; 128],
            state: 0,
            state_mask: 0,
            info: [0; 256],
            version: 0,
            info_title: [0; 64],
            info_flags: 0,
            guid: GUID(0, 0, 0, [0; 8]),
            balloon_icon: null_mut(),
        };
        put(&mut data.tip, if self.server.is_some() { txt("Varanda Servidor: ligado") } else { txt("Varanda Servidor: desligado") });
        if let Some((title, text)) = balloon {
            data.flags |= 16;
            put(&mut data.info_title, title);
            put(&mut data.info, text);
        }
        // SAFETY: `data` tem o tamanho informado.
        unsafe { Shell_NotifyIconW(message, &data) };
    }

    /// Ligado, fechar a janela só a esconde; a TV continua tocando.
    fn hides_on_close(&mut self) -> bool {
        let hides = self.server.is_some();
        if hides && !self.told_hidden {
            self.told_hidden = true;
            self.tray(1, Some((txt("O servidor continua ligado"), txt("Para desligar ou sair, use este ícone."))));
        }
        hides
    }

    // ---- mouse e teclado ----

    fn at(&self, x: f32, y: f32) -> Option<Action> {
        let (x, y) = (x / self.scale, y / self.scale);
        // O que rolou para trás das abas não responde.
        let above = x > self.side && y < self.top;
        self.hits.iter().filter(|(_, action)| !above || matches!(action, Action::Open(_))).rev().find(|(area, _)| area.has(x, y)).map(|(_, action)| action.clone())
    }

    fn set_hover(&mut self, hover: Option<Action>) {
        if hover != self.hover {
            self.hover = hover;
            self.redraw();
        }
    }

    fn moved(&mut self, x: f32, y: f32) {
        let mut event = TRACKMOUSEEVENT { size: size_of::<TRACKMOUSEEVENT>() as u32, flags: 2, hwnd: self.hwnd, hover_time: 0 };
        // SAFETY: `event` tem o tamanho informado.
        unsafe { TrackMouseEvent(&mut event) };
        let hover = self.at(x, y);
        self.set_hover(hover);
    }

    fn press(&mut self, x: f32, y: f32) {
        self.keyboard = false;
        self.pressed = self.at(x, y);
        self.focus.clone_from(&self.pressed);
        self.redraw();
    }

    fn release(&mut self, x: f32, y: f32) -> bool {
        let pressed = self.pressed.take();
        self.redraw();
        match pressed {
            Some(action) if self.at(x, y).as_ref() == Some(&action) => self.act(action),
            _ => false,
        }
    }

    fn scroll_by(&mut self, by: f32) {
        self.scroll = (self.scroll + by).clamp(0.0, (self.content - self.height).max(0.0));
        self.redraw();
    }

    fn key(&mut self, key: usize) -> bool {
        // SAFETY: consulta simples do teclado.
        let held = |key| unsafe { GetKeyState(key) } < 0;
        match key {
            0x09 if !self.hits.is_empty() => {
                let count = self.hits.len();
                let at = self.focus.as_ref().and_then(|f| self.hits.iter().position(|(_, a)| a == f));
                let next = match (at, held(0x10)) {
                    (None, false) => 0,
                    (None, true) => count - 1,
                    (Some(i), back) => (i + if back { count - 1 } else { 1 }) % count,
                };
                let (area, action) = self.hits[next].clone();
                self.focus = Some(action);
                self.keyboard = true;
                if area.x < self.side || matches!(self.focus, Some(Action::Open(_))) {
                    // A coluna da esquerda e as abas não rolam.
                } else if area.y < self.top + 8.0 {
                    self.scroll_by(area.y - self.top - 24.0);
                } else if area.y + area.h > self.height - 16.0 {
                    self.scroll_by(area.y + area.h - self.height + 40.0);
                }
                self.redraw();
            }
            0x0D if self.focus == Some(Action::Field) => return self.act(Action::ConnectTyped),
            0x0D if matches!(self.focus, Some(Action::Entry(_))) => {
                if let Some(at) = self.guide {
                    return self.act(Action::SendEntry(at));
                }
            }
            0x0D | 0x20 => {
                let focus = self.focus.clone().filter(|f| !matches!(f, Action::Field | Action::Entry(_)) && self.hits.iter().any(|(_, a)| a == f));
                self.keyboard = true;
                return focus.is_some_and(|action| self.act(action));
            }
            0x56 if held(0x11) && matches!(self.focus, Some(Action::Field | Action::Entry(_))) => self.paste(),
            0x1B if self.page == Page::Logs => return self.act(Action::Open(Page::Settings)),
            0x1B if self.page != Page::Home => return self.act(Action::Open(Page::Home)),
            0x21 => self.scroll_by(-self.height * 0.8),
            0x22 => self.scroll_by(self.height * 0.8),
            0x26 => self.scroll_by(-60.0),
            0x28 => self.scroll_by(60.0),
            _ => {}
        }
        false
    }

    fn character(&mut self, unit: u32) {
        if let Some(Action::Entry(slot)) = self.focus {
            let entry = &mut self.entry[slot];
            match char::from_u32(unit) {
                Some('\u{8}') => {
                    entry.pop();
                }
                Some(c) if !c.is_control() && entry.len() < 2000 => entry.push(c),
                _ => {}
            }
            return self.redraw();
        }
        if self.focus != Some(Action::Field) {
            return;
        }
        match char::from_u32(unit) {
            Some('\u{8}') => {
                self.typed.pop();
            }
            Some(c) if (c.is_ascii_digit() || c == '.') && self.typed.len() < 15 => self.typed.push(c),
            _ => {}
        }
        self.redraw();
    }

    fn paste(&mut self) {
        // SAFETY: o texto da área de transferência só é lido enquanto ela está aberta e travada.
        unsafe {
            if OpenClipboard(self.hwnd) == 0 {
                return;
            }
            let memory = GetClipboardData(13);
            if !memory.is_null() {
                let text = GlobalLock(memory).cast::<u16>();
                if !text.is_null() {
                    let units = (0..2000).map(|i| *text.add(i)).take_while(|u| *u != 0);
                    let pasted = units.filter_map(|u| char::from_u32(u32::from(u))).filter(|c| !c.is_control());
                    if self.focus == Some(Action::Field) {
                        self.typed = pasted.filter(|c| c.is_ascii_digit() || *c == '.').take(15).collect();
                    } else if let Some(Action::Entry(slot)) = self.focus {
                        // Colar troca o que havia: são endereços e chaves inteiros.
                        self.entry[slot] = pasted.collect::<String>().trim().into();
                    }
                    GlobalUnlock(memory);
                }
            }
            CloseClipboard();
        }
        self.redraw();
    }

    fn copy(&mut self, text: &str) {
        let text = wide(text);
        // SAFETY: a memória tem o tamanho do texto; depois de SetClipboardData ela passa a ser do Windows.
        unsafe {
            if OpenClipboard(self.hwnd) == 0 {
                return;
            }
            let memory = GlobalAlloc(2, text.len() * 2);
            let to = if memory.is_null() { null_mut() } else { GlobalLock(memory).cast::<u16>() };
            if !to.is_null() {
                to.copy_from_nonoverlapping(text.as_ptr(), text.len());
                GlobalUnlock(memory);
                EmptyClipboard();
                if SetClipboardData(13, memory).is_null() {
                    GlobalFree(memory);
                } else {
                    self.desk_note = txt("Código copiado.").into();
                }
            }
            CloseClipboard();
        }
    }

    /// Faz o que o botão diz. Devolve se o programa deve fechar.
    fn act(&mut self, action: Action) -> bool {
        match action {
            Action::Start => self.start(),
            Action::Stop | Action::CloseVideo => {
                if self.playing() {
                    self.asking = Some(action);
                    // SAFETY: só põe um aviso na fila desta janela.
                    unsafe { PostMessageW(self.hwnd, ASK, 0, 0) };
                } else {
                    self.interrupt(&action);
                }
            }
            Action::Browser => match &self.server {
                Some(server) => {
                    launch(server.panel(), "");
                }
                None => {
                    self.browse = true;
                    self.start();
                }
            },
            Action::Search => {
                if let Some(server) = &self.server {
                    server.search();
                }
            }
            Action::Connect(ip, name) => self.connect(ip, name),
            Action::ConnectTyped => match self.typed.parse::<IpAddr>() {
                Ok(ip) if varanda_servidor::util::is_local(ip) && self.page == Page::Services => return self.act(Action::Enter(ip, self.typed.clone())),
                Ok(ip) if varanda_servidor::util::is_local(ip) => self.connect(ip, self.typed.clone()),
                _ => {
                    let note = txt("Digite o IP como aparece na TV, por exemplo 192.168.0.10.").into();
                    if self.page == Page::Services { self.desk_note = note } else { self.notice = note }
                }
            },
            Action::Forget(ip) => {
                if let Some(server) = self.server.clone() {
                    self.work(move || {
                        server.forget(ip);
                        Event::Done
                    });
                }
            }
            Action::Share => {
                if let Some(server) = &self.server {
                    server.share(!self.view.sharing);
                }
            }
            Action::Motion => {
                self.animate = !self.animate;
                let _ = std::fs::create_dir_all(&self.launch.data);
                let _ = std::fs::write(self.launch.data.join(MOTION_FILE), if self.animate { "sim" } else { "nao" });
            }
            Action::Manual => {
                self.manual = !self.manual;
                if self.manual {
                    self.focus = Some(Action::Field);
                }
            }
            Action::Field | Action::Entry(_) => {}
            Action::Open(page) => {
                self.page = page;
                self.desk_note.clear();
                self.export_note.clear();
                self.manual = false;
                self.scroll = 0.0;
                self.since = 0.0;
                self.animate_from_now();
            }
            Action::Guide(at) => {
                self.guide = if self.guide == Some(at) { None } else { Some(at) };
                self.entry = Default::default();
                self.login_way = false;
                self.desk_note.clear();
                self.shown_guide.clear();
            }
            Action::Way(login) => {
                self.login_way = login;
                self.desk_note.clear();
                self.focus = Some(Action::Entry(0));
                self.entry = Default::default();
            }
            Action::Site(at) => {
                launch(GUIDES[at].site.1, "");
            }
            Action::Approve(link) => {
                launch(link, "");
            }
            Action::Copy(text) => self.copy(&text),
            Action::Enter(ip, name) => {
                self.desk_note = fill("Chamando {}", &[&name]);
                let desk = Arc::clone(&self.desk);
                self.work(move || Event::Entered(name, desk.enter(ip)));
            }
            Action::SendEntry(at) => {
                let guide = &GUIDES[at];
                let login = guide.has_login() && self.login_way;
                let text = if login { services::join_login(&self.entry) } else { Some(self.entry[0].trim().to_string()).filter(|text| guide.field.is_none() || !text.is_empty()) };
                if self.desk.state().board.is_none() {
                    self.desk_note = txt("Para enviar, escolha primeiro a sua TV, no alto desta tela.").into();
                } else if let Some(text) = text {
                    self.sent = Some(at);
                    self.desk_note.clear();
                    let desk = Arc::clone(&self.desk);
                    self.work(move || Event::Sent(at, desk.send(guide.id, &text)));
                } else {
                    self.desk_note = if login { txt("Preencha todos os campos antes de enviar.") } else { txt("Preencha o campo antes de enviar.") }.into();
                }
            }
            Action::Download => {
                launch(DOWNLOAD, "");
            }
            Action::Later => self.silence(&format!("adiar {}", now() + THREE_DAYS)),
            Action::Ignore => {
                let version = self.news.as_ref().map(|n| n.version.clone()).unwrap_or_default();
                self.silence(&format!("ignorar {version}"));
            }
            Action::Check => self.check(true),
            Action::Export | Action::Send => {
                let (server, send) = (self.server.clone(), action == Action::Send);
                self.work(move || Event::Exported(export(server.as_deref(), send)));
            }
            Action::OnDesktop => self.on_desktop = !self.on_desktop,
            Action::Install => {
                self.phase = Phase::Installing;
                self.problem.clear();
                let on_desktop = self.on_desktop;
                self.work(move || Event::Installed(setup::install(on_desktop).map_err(|e| e.to_string())));
            }
            Action::Portable => return std::env::current_exe().is_ok_and(|own| launch(own, "--sem-instalar")),
        }
        self.refresh();
        false
    }

    fn connect(&mut self, ip: IpAddr, name: String) {
        let Some(server) = self.server.clone() else { return };
        self.notice = fill("Chamando {}", &[&name]);
        self.work(move || {
            let answered = server.offer(ip);
            Event::Offered(name, answered)
        });
    }

    // ---- desenho ----

    fn paint(&mut self, screen: Handle) {
        let elapsed = std::mem::replace(&mut self.painted, Instant::now()).elapsed().as_secs_f32();
        // Depois de um tempo parada, a janela recomeça do primeiro quadro.
        self.dt = if self.ticking { elapsed.min(0.04) } else { 0.0 };
        self.since += self.dt;
        self.settled += self.dt;
        self.clock += self.dt;
        self.moving = false;
        let mut area = RECT::default();
        // SAFETY: a imagem intermediária é criada, usada e apagada aqui.
        unsafe {
            GetClientRect(self.hwnd, &mut area);
            let dc = CreateCompatibleDC(screen);
            let bitmap = CreateCompatibleBitmap(screen, area.right.max(1), area.bottom.max(1));
            let old = SelectObject(dc, bitmap);
            let mut fonts = std::mem::replace(&mut self.fonts, Fonts::empty());
            let mut canvas = Canvas::new(dc, self.scale, &mut fonts);
            self.draw(&mut canvas, area.right as f32 / self.scale, area.bottom as f32 / self.scale);
            drop(canvas);
            self.fonts = fonts;
            BitBlt(screen, 0, 0, area.right, area.bottom, dc, 0, 0, 0x00CC_0020);
            SelectObject(dc, old);
            DeleteObject(bitmap);
            DeleteDC(dc);
        }
        let busy = self.animate && (self.moving || self.since < 1.2) || self.open != self.open_target();
        if busy && !self.ticking {
            self.animate_from_now();
        } else if !busy && self.ticking {
            self.rest();
        }
    }

    fn draw(&mut self, c: &mut Canvas, width: f32, height: f32) {
        self.hits.clear();
        self.height = height;
        self.scroll = self.scroll.clamp(0.0, (self.content - height).max(0.0));
        let setup = matches!(self.phase, Phase::Setup | Phase::Installing);
        self.side = (width * 0.42).min(389.0);
        c.fill(Rect::new(0.0, 0.0, self.side, height), 0.0, SIDE);
        c.back = SIDE;
        self.draw_side(c, self.side, height);
        (c.back, c.fade, c.lift) = (BASE, 1.0, 0.0);
        let x = self.side + 31.0;
        let w = (width - x - 31.0).min(640.0);
        self.top = if setup { 0.0 } else { 98.0 };
        if !setup {
            self.draw_tabs(c, x, w);
        }
        c.view = Some(Rect::new(self.side, self.top, width - self.side, height - self.top));
        c.clip(None);
        let y = self.top + 14.0 - self.scroll;
        match self.page {
            _ if setup => self.draw_setup(c, x, y + 30.0, w),
            Page::Home if self.phase == Phase::On => self.draw_on(c, x, y, w),
            Page::Home => self.draw_off(c, x, y, w),
            Page::Services => self.draw_services(c, x, y, w),
            Page::Settings => self.draw_settings(c, x, y, w),
            Page::Logs => self.draw_logs(c, x, y, w),
        }
        c.view = None;
        c.clip(None);
        (c.fade, c.lift) = (1.0, 0.0);
        if self.content > height + 1.0 {
            let room = height - self.top;
            let bar = (room * room / (self.content - self.top)).max(32.0);
            let top = self.top + (room - bar) * self.scroll / (self.content - height);
            c.fill(Rect::new(width - 8.0, top + 3.0, 4.0, bar - 6.0), 2.0, EDGE);
        }
    }

    fn draw_tabs(&mut self, c: &mut Canvas, x: f32, w: f32) {
        let wide = ((w - 12.0) / 3.0).min(150.0);
        let here = if self.page == Page::Logs { Page::Settings } else { self.page };
        for (at, (page, label)) in [(Page::Home, txt("Servidor")), (Page::Services, txt("Serviços da TV")), (Page::Settings, txt("Ajustes"))].into_iter().enumerate() {
            let area = Rect::new(x + (wide + 6.0) * at as f32, 30.0, wide, 48.0);
            let action = Action::Open(page);
            let hover = f32::from(u8::from(self.state(&action).0));
            let hover = self.ease(&format!("sobre {action:?}"), hover, 0.0);
            let on = self.ease(&format!("aba {at}"), f32::from(u8::from(page == here)), f32::from(u8::from(page == here)));
            c.fill(area, 24.0, mix(mix(BASE, PANEL, hover), WHITE, on));
            c.line(label, area, 15.5, if page == here { Face::Strong } else { Face::Text }, mix(CLEAR, INK, on), Align::Center);
            self.ring(c, area, 24.0, &action);
            self.hits.push((area, action));
        }
    }

    /// A coluna da esquerda: o nome, o quadro e como as coisas estão.
    fn draw_side(&mut self, c: &mut Canvas, side: f32, height: f32) {
        let (x, w) = (31.0, side - 62.0);
        c.symbol(x + 16.0, 51.0, 38.0, (0.0, 0.0), WHITE, AMBER);
        c.line("Varanda", Rect::new(x + 43.0, 31.0, w - 43.0, 40.0), 32.0, Face::Title, WHITE, Align::Left);
        let room = Rect::new(x, 92.0, w, (w * 95.0 / 118.0).min(height - 92.0 - 230.0).max(120.0));
        let (middle, center) = (room.x + room.w / 2.0, room.y + room.h / 2.0);
        let size = room.h.min(room.w) * 0.62;
        self.enter_from(c, self.settled, 0.0);
        c.fill(room, 10.0, PANEL);
        let view = self.view.clone();
        let video = view.video.as_ref();
        let failed = video.is_some_and(|v| v.error.is_some());
        let ready = view.tvs.iter().any(|(_, link)| *link == Link::Connected);
        match self.phase {
            Phase::Setup => c.symbol(middle, center, size, (0.0, 0.0), WHITE, AMBER),
            Phase::Installing | Phase::Starting => self.waiting(c, middle, center, size),
            Phase::Off if !self.problem.is_empty() => c.fallen(middle, center, size),
            Phase::Off => {
                let open = smooth(self.open);
                c.symbol(middle, center, size, (0.0, 0.0), mix(FADED, WHITE, open), mix(EDGE, AMBER, open));
            }
            Phase::On if failed || view.address.is_none() => c.fallen(middle, center, size),
            Phase::On => match (video, &mut self.picture) {
                (Some(_), Some(picture)) => c.picture(picture, room, 10.0),
                (Some(video), None) if video.state != "ready" => self.waiting(c, middle, center, size),
                (Some(_), None) => c.symbol(middle, center, size, (0.0, 0.0), WHITE, AMBER),
                (None, _) => self.draw_link(c, room, &view),
            },
        }
        let playing = video.filter(|_| self.phase == Phase::On && !failed);
        let (title, text) = match self.phase {
            Phase::Setup | Phase::Installing => return,
            Phase::Starting => (txt("Ligando"), txt("Preparando a conexão com a TV.").to_string()),
            Phase::Off if self.problem.is_empty() => (txt("Servidor desligado"), txt("Ligue para a TV tocar torrents por este computador.").into()),
            Phase::Off => (txt("O servidor não ligou"), self.problem.clone()),
            Phase::On if failed => (txt("O vídeo não abriu"), txt("O servidor continua ligado.").into()),
            Phase::On if view.address.is_none() => (txt("Sem rede"), txt("Conecte este computador à mesma rede da TV.").into()),
            Phase::On if playing.is_some() => ("", playing.map(progress).unwrap_or_default()),
            Phase::On if ready => (txt("Pronto para a TV"), txt("Escolha o filme na TV. Você pode fechar esta janela: o servidor continua ligado.").into()),
            Phase::On => (txt("Conecte sua TV"), txt("Na TV, abra o Varanda, vá em Ajustes e depois Torrents. Então clique em Conectar aqui.").into()),
        };
        let mut y = room.y + room.h + 24.0;
        self.enter_from(c, self.settled, 1.0);
        y += match playing {
            // O nome de um arquivo pode ser enorme: fica em uma linha.
            Some(video) => {
                c.line(video_name(video), Rect::new(x, y, w, 38.0), 27.0, Face::Title, WHITE, Align::Left);
                38.0
            }
            None => c.block(title, x, y, w, 30.0, Face::Title, WHITE, Align::Left),
        } + 6.0;
        y += c.block(&text, x, y, w, 16.0, Face::Text, SOFT, Align::Left) + 18.0;
        if self.phase == Phase::On {
            self.enter_from(c, self.settled, 2.0);
            let label = txt("Desligar");
            let wide = c.width(label, 15.0, Face::Strong) + 40.0;
            self.button(c, Rect::new(x, y, wide, 44.0), label, 15.0, Look::Outline, Action::Stop);
        }
    }

    fn state(&self, action: &Action) -> (bool, bool) {
        let hover = self.hover.as_ref() == Some(action);
        (hover, hover && self.pressed.as_ref() == Some(action))
    }

    fn ring(&self, c: &Canvas, area: Rect, radius: f32, action: &Action) {
        if self.keyboard && self.focus.as_ref() == Some(action) {
            c.border(area.grown(4.0), radius + 4.0, AMBER, 2.0);
        }
    }

    fn button(&mut self, c: &mut Canvas, area: Rect, label: &str, size: f32, look: Look, action: Action) {
        let (hover, pressed) = self.state(&action);
        let hit = area;
        let hover = self.ease(&format!("sobre {action:?}"), f32::from(u8::from(hover)), 0.0);
        let pressed = self.ease(&format!("aperto {action:?}"), f32::from(u8::from(pressed)), 0.0);
        let area = area.grown(-1.5 * pressed);
        let radius = 10.0;
        let color = match look {
            Look::Filled => {
                c.fill(area, radius, mix(WHITE, 0xDADCE0, hover.max(pressed)));
                INK
            }
            Look::Outline => {
                c.fill(area, radius, mix(BUTTON, RAISED, hover.max(pressed)));
                WHITE
            }
            Look::Plain => {
                let color = mix(CLEAR, WHITE, hover);
                let wide = c.width(label, size, Face::Strong);
                c.fill(Rect::new(area.x + (area.w - wide) / 2.0, area.y + area.h / 2.0 + size * 0.62, wide, 1.0), 0.0, mix(EDGE, color, 0.5 + 0.5 * hover));
                color
            }
        };
        c.line(label, area, size, Face::Strong, color, Align::Center);
        self.ring(c, area, radius, &action);
        self.hits.push((hit, action));
    }

    /// Campo de texto. Com o texto maior que ele, mostra o fim, onde se digita.
    fn field(&mut self, c: &mut Canvas, area: Rect, back: u32, text: &str, example: &str, action: Action) {
        let focused = self.focus.as_ref() == Some(&action);
        c.fill(area, 10.0, back);
        if focused {
            c.border(area, 10.0, AMBER, 2.0);
        }
        let inner = Rect::new(area.x + 14.0, area.y, area.w - 28.0, area.h);
        if text.is_empty() && !focused {
            c.line(example, inner, 15.0, Face::Text, SOFT, Align::Left);
        } else {
            let shown = tail_that_fits(text, |part| c.width(part, 15.0, Face::Text) <= inner.w - 4.0);
            c.line(shown, inner, 15.0, Face::Text, WHITE, Align::Left);
            if focused {
                let end = c.width(shown, 15.0, Face::Text);
                c.fill(Rect::new(inner.x + end + 1.0, area.y + 12.0, 1.5, area.h - 24.0), 0.0, AMBER);
            }
        }
        self.hits.push((area, action));
    }

    fn switch(&mut self, c: &mut Canvas, x: f32, y: f32, w: f32, title: &str, detail: &str, on: bool, action: Action) -> f32 {
        let text = w - 76.0;
        let mut h = c.block(title, x, y, text, 16.5, Face::Strong, WHITE, Align::Left);
        if !detail.is_empty() {
            h += 3.0 + c.block(detail, x, y + h + 3.0, text, 13.5, Face::Text, SOFT, Align::Left);
        }
        let hover = self.state(&action).0;
        let track = Rect::new(x + w - 52.0, y + (h - 32.0) / 2.0, 52.0, 32.0);
        let side = f32::from(u8::from(on));
        let side = self.ease(&format!("chave {title}"), side, side);
        c.fill(track, 16.0, mix(if hover { FADED } else { EDGE }, AMBER, side));
        // No meio do caminho o botão estica, como se fosse puxado.
        let stretch = 6.0 * (1.0 - (side * 2.0 - 1.0).abs());
        c.fill(Rect::new(track.x + 4.0 + 20.0 * side - stretch / 2.0, track.y + 4.0, 24.0 + stretch, 24.0), 12.0, mix(WHITE, INK, side));
        self.ring(c, track, 16.0, &action);
        self.hits.push((Rect::new(x, y - 8.0, w, h + 16.0), action));
        h
    }

    /// Uma chave em um cartão só dela. Devolve a altura.
    fn switch_card(&mut self, c: &mut Canvas, x: f32, y: f32, w: f32, title: &str, detail: &str, on: bool, action: Action) -> f32 {
        // O cartão vem antes do texto, então mede o texto primeiro.
        let text = w - 36.0 - 76.0;
        let mut tall = c.block(title, -9999.0, 0.0, text, 16.5, Face::Strong, WHITE, Align::Left);
        if !detail.is_empty() {
            tall += 3.0 + c.block(detail, -9999.0, 0.0, text, 13.5, Face::Text, SOFT, Align::Left);
        }
        let h = (tall + 32.0).max(68.0);
        c.fill(Rect::new(x, y, w, h), 12.0, PANEL);
        self.switch(c, x + 18.0, y + (h - tall) / 2.0, w - 36.0, title, detail, on, action);
        h
    }

    /// Aviso de versão nova. Devolve a altura.
    fn draw_news(&mut self, c: &mut Canvas, x: f32, y: f32, w: f32) -> f32 {
        let Some(news) = self.news.clone() else {
            self.moves.remove("novidade");
            return 0.0;
        };
        let shown = self.ease("novidade", 1.0, 0.0);
        let inner = w - 40.0;
        // O fundo depende da altura do texto, então mede antes de desenhar.
        let notes = if news.notes.is_empty() { 0.0 } else { 8.0 + c.block(&news.notes, -9999.0, 0.0, inner, 13.5, Face::Text, SOFT, Align::Left) };
        let h = 20.0 + 22.0 + notes + 18.0 + 40.0 + 20.0;
        c.clip(Some(Rect::new(x - 8.0, y - 8.0, w + 16.0, h * shown + 16.0)));
        c.fade *= shown;
        c.fill(Rect::new(x, y, w, h), 12.0, PANEL);
        c.line(&fill("Versão {} disponível", &[&news.version]), Rect::new(x + 20.0, y + 20.0, inner, 22.0), 17.0, Face::Strong, WHITE, Align::Left);
        if notes > 0.0 {
            c.block(&news.notes, x + 20.0, y + 50.0, inner, 13.5, Face::Text, SOFT, Align::Left);
        }
        let row = y + h - 60.0;
        self.button(c, Rect::new(x + 20.0, row, 96.0, 40.0), txt("Baixar"), 14.5, Look::Filled, Action::Download);
        self.button(c, Rect::new(x + 128.0, row, 134.0, 40.0), txt("Lembrar depois"), 14.5, Look::Outline, Action::Later);
        self.button(c, Rect::new(x + 270.0, row, 82.0, 40.0), txt("Ignorar"), 14.5, Look::Plain, Action::Ignore);
        c.clip(None);
        h * shown
    }

    fn draw_settings(&mut self, c: &mut Canvas, x: f32, y: f32, w: f32) {
        let mut y = y;
        self.enter(c, 0.0);
        c.line(txt("Ajustes"), Rect::new(x, y, w, 40.0), 30.0, Face::Title, WHITE, Align::Left);
        y += 54.0;
        self.enter(c, 1.0);
        if self.phase == Phase::On {
            y += self.switch_card(c, x, y, w, txt("Compartilhar enquanto assiste"), share_note(), self.view.sharing, Action::Share) + 9.0;
        }
        y += self.switch_card(c, x, y, w, txt("Animações"), "", self.animate, Action::Motion) + 18.0;
        self.enter(c, 2.0);
        let mut left = x;
        for (label, action) in [(txt("Registros"), Action::Open(Page::Logs)), (txt("Abrir no navegador"), Action::Browser)] {
            let wide = c.width(label, 15.0, Face::Strong) + 40.0;
            self.button(c, Rect::new(left, y, wide, 44.0), label, 15.0, Look::Outline, action);
            left += wide + 10.0;
        }
        y += 60.0;
        let label = txt("Procurar atualização");
        let button = c.width(label, 14.0, Face::Strong);
        let text = if self.update_note.is_empty() { fill("Versão {}", &[update::CURRENT]) } else { self.update_note.to_string() };
        c.line(&text, Rect::new(x, y, w - button - 12.0, 32.0), 14.0, Face::Text, SOFT, Align::Left);
        self.button(c, Rect::new(x + w - button, y, button, 32.0), label, 14.0, Look::Plain, Action::Check);
        self.content = y + 56.0 + self.scroll;
    }

    /// O que o servidor fez, da linha mais nova para a mais antiga.
    fn draw_logs(&mut self, c: &mut Canvas, x: f32, y: f32, w: f32) {
        let mut y = y;
        self.enter(c, 0.0);
        c.line(txt("Registros"), Rect::new(x, y, w - 110.0, 40.0), 30.0, Face::Title, WHITE, Align::Left);
        self.button(c, Rect::new(x + w - 90.0, y, 90.0, 40.0), txt("Voltar"), 14.5, Look::Outline, Action::Open(Page::Settings));
        y += 54.0;
        self.enter(c, 1.0);
        y += c.block(txt("O que o servidor fez, para achar problemas. Não inclui nomes de vídeos nem chaves; os endereços são os da sua rede de casa. Nada é enviado sem você pedir."), x, y, w, 14.0, Face::Text, SOFT, Align::Left) + 18.0;
        self.button(c, Rect::new(x, y, 164.0, 42.0), txt("Enviar por e-mail"), 14.5, Look::Filled, Action::Send);
        self.button(c, Rect::new(x + 174.0, y, 158.0, 42.0), txt("Exportar relatório"), 14.5, Look::Outline, Action::Export);
        y += 58.0;
        let note = self.export_note.clone();
        if !note.is_empty() {
            y += c.block(&note, x, y, w, 13.5, Face::Text, WHITE, Align::Left) + 16.0;
        }
        c.fill(Rect::new(x, y, w, 1.0), 0.0, BUTTON);
        y += 14.0;
        self.enter(c, 2.0);
        for line in journal::recent(200) {
            // "2026-12-26 20:07:20 texto": o ano não ajuda aqui.
            let (when, text) = match (line.get(5..7), line.get(8..10), line.get(11..19), line.get(20..)) {
                (Some(month), Some(day), Some(time), Some(text)) => (format!("{day}/{month} {time}"), text),
                _ => (String::new(), line.as_str()),
            };
            c.line(&when, Rect::new(x, y, 98.0, 17.0), 12.5, Face::Text, SOFT, Align::Left);
            y += c.block(text, x + 104.0, y, w - 104.0, 13.0, Face::Text, WHITE, Align::Left) + 9.0;
        }
        self.content = y + 20.0 + self.scroll;
    }

    /// Os serviços da TV: escolher a TV, seguir os passos e enviar daqui.
    fn draw_services(&mut self, c: &mut Canvas, x: f32, y: f32, w: f32) {
        let mut y = y;
        let before = self.scroll;
        self.enter(c, 0.0);
        y += c.block(txt("Escolha um serviço, siga os passos e envie daqui, sem digitar com o controle."), x, y, w, 16.0, Face::Text, CLEAR, Align::Left) + 24.0;
        self.enter(c, 1.0);
        c.line(txt("Sua TV"), Rect::new(x, y, w, 26.0), 22.0, Face::Title, WHITE, Align::Left);
        y += 38.0;
        let state = self.desk.state();
        let seen: Vec<_> = state.tvs.iter().filter(|(_, door)| *door != Door::Closed).collect();
        for (tv, door) in &seen {
            c.fill(Rect::new(x, y, w, 64.0), 12.0, PANEL);
            c.tv(x + 34.0, y + 44.0, 32.0, if *door == Door::Open { WHITE } else { SOFT });
            c.line(&tv.name, Rect::new(x + 66.0, y + 11.0, w - 170.0, 22.0), 15.5, Face::Strong, WHITE, Align::Left);
            let (text, indent) = match door {
                Door::Open => (txt("Pronta para receber"), 0.0),
                Door::Waiting => (txt("Confirme na tela da TV"), 26.0),
                _ => (txt("Tela Serviços aberta"), 0.0),
            };
            if indent > 0.0 {
                self.waiting(c, x + 75.0, y + 43.0, 20.0);
            }
            c.line(&format!("{text} ({})", tv.ip), Rect::new(x + 66.0 + indent, y + 33.0, w - 80.0 - indent - if *door == Door::Ask { 90.0 } else { 0.0 }, 20.0), 13.5, Face::Text, SOFT, Align::Left);
            if *door == Door::Ask {
                self.button(c, Rect::new(x + w - 88.0, y + 12.0, 74.0, 40.0), txt("Usar"), 14.5, Look::Filled, Action::Enter(tv.ip, tv.name.clone()));
            }
            y += 72.0;
        }
        if let Some(name) = twin(seen.iter().map(|(tv, _)| tv.name.as_str())) {
            y += c.block(&twin_note(name), x, y, w, 13.5, Face::Text, WHITE, Align::Left) + 10.0;
        }
        if seen.is_empty() {
            self.waiting(c, x + 9.0, y + 10.0, 20.0);
            y += c.block(txt(TV_STEP), x + 28.0, y, w - 28.0, 14.5, Face::Text, SOFT, Align::Left) + 8.0;
            let label = txt("Minha TV não apareceu");
            let width = c.width(label, 14.0, Face::Strong);
            self.button(c, Rect::new(x, y, width, 32.0), label, 14.0, Look::Plain, Action::Manual);
            y += 38.0;
            if self.manual {
                y += c.block(txt("Ela precisa estar na mesma rede. Digite o IP dela, que fica em Configurações, Rede, Sobre."), x, y, w, 13.5, Face::Text, SOFT, Align::Left) + 10.0;
                let typed = self.typed.clone();
                self.field(c, Rect::new(x, y, w - 92.0, 42.0), PANEL, &typed, "192.168.0.10", Action::Field);
                self.button(c, Rect::new(x + w - 80.0, y, 80.0, 42.0), txt("Usar"), 14.5, Look::Filled, Action::ConnectTyped);
                y += 50.0;
            }
        }
        let board = state.board;
        // O aviso fica perto do que a pessoa está fazendo: no guia aberto ou, sem ele, na TV.
        let told = board.as_ref().filter(|_| self.sent.is_none() || self.sent == self.guide).map(|b| b.note.clone());
        let note = if self.desk_note.is_empty() { told.unwrap_or_default() } else { self.desk_note.clone() };
        if self.guide.is_none() && !note.is_empty() {
            y += c.block(&note, x, y + 4.0, w, 14.5, Face::Text, WHITE, Align::Left) + 8.0;
        }
        y += 20.0;
        self.enter(c, 2.0);
        c.line(txt("Serviços"), Rect::new(x, y, w, 26.0), 22.0, Face::Title, WHITE, Align::Left);
        y += 36.0;
        let mut group = "";
        for (at, guide) in GUIDES.iter().enumerate() {
            if guide.group != group {
                y += if group.is_empty() { 0.0 } else { 10.0 };
                group = guide.group;
                c.line(txt(group), Rect::new(x, y, w, 20.0), 13.5, Face::Strong, SOFT, Align::Left);
                y += 28.0;
            }
            let on = board.as_ref().is_some_and(|b| b.on.contains(&guide.id));
            let open = self.guide == Some(at);
            let login = board.as_ref().and_then(|b| b.login.clone()).filter(|l| open && l.service == guide.id);
            // O cartão vem antes do texto, então mede fora da tela primeiro.
            let tall = if open { self.draw_guide(c, x - 9999.0, 0.0, w, at, guide, login.as_ref(), &note) } else { 0.0 };
            if open {
                let now = format!("{at} {}", login.as_ref().map_or("", |l| l.code.as_str()));
                if now != self.shown_guide {
                    self.shown_guide = now;
                    // Rola só o que falta para caber, sem tirar o começo da vista. Vale no próximo quadro.
                    self.scroll += (y + 62.0 + tall + 20.0 - self.height).min(y - self.top - 16.0).max(0.0);
                    self.moving = true;
                    self.redraw();
                }
            }
            c.fill(Rect::new(x, y, w, 62.0 + tall), 12.0, PANEL);
            let row = Rect::new(x, y, w, 62.0);
            let action = Action::Guide(at);
            let hover = f32::from(u8::from(self.state(&action).0));
            let hover = self.ease(&format!("sobre {action:?}"), hover, 0.0);
            if hover > 0.0 {
                c.fill(row, 12.0, mix(PANEL, RAISED, hover * 0.4));
            }
            self.ring(c, row, 12.0, &action);
            self.hits.push((row, action));
            if self.icons.is_empty() {
                self.icons = GUIDES.iter().map(|g| services::icon(g.id).and_then(Picture::read)).collect();
            }
            if let Some(Some(icon)) = self.icons.get_mut(at) {
                c.picture(icon, Rect::new(x + 14.0, y + 13.0, 36.0, 36.0), 8.0);
            }
            c.line(txt(guide.name), Rect::new(x + 64.0, y, w * 0.6, 62.0), 16.5, Face::Strong, WHITE, Align::Left);
            let state = if on { txt("Conectado") } else { txt(guide.price) };
            let width = c.width(state, 13.5, Face::Text);
            c.line(state, Rect::new(x + w - 18.0 - width, y, width + 1.0, 62.0), 13.5, Face::Text, if on { AMBER } else { SOFT }, Align::Left);
            y += 62.0;
            if open {
                self.draw_guide(c, x, y, w, at, guide, login.as_ref(), &note);
                y += tall;
            }
            y += 8.0;
        }
        // O que rolou neste desenho ainda não estava nas posições acima.
        self.content = y + 24.0 + before;
    }

    /// O que há dentro de um guia aberto. Devolve a altura. Fora da tela, serve só para medir.
    fn draw_guide(&mut self, c: &mut Canvas, x: f32, top: f32, w: f32, at: usize, guide: &services::Guide, login: Option<&services::Login>, note: &str) -> f32 {
        let (left, inner) = (x + 18.0, w - 36.0);
        let before = self.hits.len();
        let mut y = top + 10.0;
        y += c.block(txt(guide.about), left, y, inner, 14.0, Face::Text, SOFT, Align::Left) + 12.0;
        for (i, step) in guide.steps.iter().enumerate() {
            let mark = Rect::new(left, y, 30.0, 30.0);
            c.fill(mark, 8.0, RAISED);
            c.line(&(i + 1).to_string(), mark, 14.5, Face::Strong, WHITE, Align::Center);
            y += c.block(txt(step), left + 42.0, y + 5.0, inner - 42.0, 14.5, Face::Text, WHITE, Align::Left).max(20.0) + 16.0;
        }
        y += 8.0;
        let site = c.width(txt(guide.site.0), 14.5, Face::Strong) + 36.0;
        self.button(c, Rect::new(left, y, site, 40.0), txt(guide.site.0), 14.5, Look::Outline, Action::Site(at));
        if let Some((label, example)) = guide.field {
            y += 54.0;
            if guide.has_login() {
                let half = (inner - 8.0) / 2.0;
                for (i, name) in services::WAYS.iter().enumerate() {
                    let look = if self.login_way == (i == 1) { Look::Filled } else { Look::Outline };
                    self.button(c, Rect::new(left + (half + 8.0) * i as f32, y, half, 38.0), txt(name), 13.5, look, Action::Way(i == 1));
                }
                y += 52.0;
            }
            let boxes = if guide.has_login() && self.login_way { &services::LOGIN[..] } else { &[(label, example)][..] };
            for (slot, (label, example)) in boxes.iter().enumerate() {
                if slot > 0 {
                    y += 54.0;
                }
                c.line(txt(label), Rect::new(left, y, inner, 20.0), 14.5, Face::Strong, WHITE, Align::Left);
                y += 26.0;
                let entry = self.entry[slot].clone();
                // O botão Enviar fica ao lado da última caixa.
                let width = if slot + 1 == boxes.len() { inner - 96.0 } else { inner };
                self.field(c, Rect::new(left, y, width, 42.0), BASE, &entry, txt(example), Action::Entry(slot));
            }
            self.button(c, Rect::new(left + inner - 86.0, y, 86.0, 42.0), txt("Enviar"), 14.5, Look::Filled, Action::SendEntry(at));
            y += 42.0;
        } else {
            self.button(c, Rect::new(left + site + 10.0, y, 134.0, 40.0), txt("Pedir código"), 14.5, Look::Filled, Action::SendEntry(at));
            y += 40.0;
        }
        if let Some(login) = login {
            y += 16.0;
            let copy = c.width(txt("Copiar código"), 14.5, Face::Strong) + 36.0;
            // Na janela estreita, o segundo botão desce.
            let below = !login.link.is_empty() && inner < 236.0 + copy;
            let tall = if below { 188.0 } else { 142.0 };
            c.fill(Rect::new(left, y, inner, tall), 10.0, BASE);
            c.line(txt("Código da TV"), Rect::new(left + 16.0, y + 12.0, inner - 32.0, 18.0), 13.5, Face::Text, SOFT, Align::Center);
            c.line(&login.code, Rect::new(left + 16.0, y + 30.0, inner - 32.0, 52.0), 40.0, Face::Strong, AMBER, Align::Center);
            let mut button = left + 16.0;
            if !login.link.is_empty() {
                self.button(c, Rect::new(button, y + 90.0, 194.0, 38.0), txt("Abrir página e aprovar"), 14.5, Look::Filled, Action::Approve(login.link.clone()));
                button += if below { 0.0 } else { 204.0 };
            }
            let row = if below { y + 136.0 } else { y + 90.0 };
            self.button(c, Rect::new(button, row, copy, 38.0), txt("Copiar código"), 14.5, Look::Outline, Action::Copy(login.code.clone()));
            y += tall;
        }
        if !note.is_empty() {
            y += 14.0 + c.block(note, left, y + 14.0, inner, 14.5, Face::Text, WHITE, Align::Left);
        }
        if x < -5000.0 {
            self.hits.truncate(before);
        }
        y + 20.0 - top
    }

    /// Servidor desligado ou ligando.
    fn draw_off(&mut self, c: &mut Canvas, x: f32, y: f32, w: f32) {
        let mut y = y;
        self.enter(c, 0.0);
        let news = self.draw_news(c, x, y, w);
        if news > 0.0 {
            y += news + 24.0;
        }
        self.enter(c, 1.0);
        if self.phase == Phase::Off {
            let label = if self.problem.is_empty() { txt("Ligar o servidor") } else { txt("Tentar de novo") };
            self.button(c, Rect::new(x, y, 300.0f32.min(w), 54.0), label, 17.0, Look::Filled, Action::Start);
        }
        self.content = y + 54.0 + 24.0 + self.scroll;
    }

    fn draw_setup(&mut self, c: &mut Canvas, x: f32, y: f32, w: f32) {
        let busy = self.phase == Phase::Installing;
        self.enter(c, 1.0);
        let (title, label) = match self.installed.as_deref() {
            None => (txt("Instalar o Varanda Servidor").to_string(), txt("Instalar")),
            Some(old) if old == update::CURRENT => (fill("A versão {} já está instalada", &[old]), txt("Instalar de novo")),
            Some(_) => (fill("Atualizar para a versão {}", &[update::CURRENT]), txt("Atualizar")),
        };
        let mut at = y;
        at += c.block(&title, x, at, w, 32.0, Face::Title, WHITE, Align::Left) + 10.0;
        let text = if self.problem.is_empty() { txt("Ele baixa o torrent neste computador e envia o vídeo para a sua TV Roku. Ocupa menos de 2 MB e não pede senha de administrador.") } else { &self.problem }.to_string();
        self.enter(c, 2.0);
        at += c.block(&text, x, at, w, 16.0, Face::Text, CLEAR, Align::Left) + 24.0;
        self.enter(c, 3.0);
        at += self.switch_card(c, x, at, w, txt("Atalho na área de trabalho"), "", self.on_desktop, Action::OnDesktop) + 24.0;
        self.enter(c, 4.0);
        if busy {
            c.line(txt("Instalando"), Rect::new(x, at, w, 54.0), 17.0, Face::Strong, SOFT, Align::Left);
            self.hits.clear();
        } else {
            self.button(c, Rect::new(x, at, 230.0, 54.0), label, 17.0, Look::Filled, Action::Install);
            let label = txt("Usar sem instalar");
            let wide = c.width(label, 15.0, Face::Strong);
            self.button(c, Rect::new(x, at + 66.0, wide, 36.0), label, 15.0, Look::Plain, Action::Portable);
        }
        self.content = at + 66.0 + 36.0 + 20.0 + self.scroll;
    }

    fn draw_on(&mut self, c: &mut Canvas, x: f32, y: f32, w: f32) {
        let mut y = y;
        self.enter(c, 0.0);
        let news = self.draw_news(c, x, y, w);
        if news > 0.0 {
            y += news + 24.0;
        }
        let view = self.view.clone();
        self.enter(c, 1.0);
        if let Some(video) = &view.video {
            let shown = self.ease("video", 1.0, 0.0);
            c.fade *= shown;
            y += (self.draw_video(c, x, y, w, video) + 30.0) * shown;
        } else {
            self.moves.remove("video");
        }
        self.enter(c, 3.0);
        c.line("TVs", Rect::new(x, y, 100.0, 32.0), 24.0, Face::Title, WHITE, Align::Left);
        if view.searching {
            let width = c.width(txt("Procurando"), 14.0, Face::Text);
            c.line(txt("Procurando"), Rect::new(x + w - width, y, width + 1.0, 32.0), 14.0, Face::Text, SOFT, Align::Left);
            self.waiting(c, x + w - width - 16.0, y + 15.0, 20.0);
        } else {
            let width = c.width(txt("Procurar de novo"), 14.0, Face::Strong);
            self.button(c, Rect::new(x + w - width, y, width, 32.0), txt("Procurar de novo"), 14.0, Look::Plain, Action::Search);
        }
        y += 42.0;
        for (tv, link) in &view.tvs {
            // Cada TV encontrada entra na lista por conta própria.
            let shown = self.ease(&format!("tv {}", tv.ip), 1.0, 0.0);
            self.enter(c, 4.0);
            c.fade *= shown;
            c.lift += (1.0 - shown) * 10.0;
            let (label, look, action) = match link {
                Link::Connected => (txt("Desconectar"), Look::Outline, Action::Forget(tv.ip)),
                _ => (txt("Conectar"), Look::Filled, Action::Connect(tv.ip, tv.name.clone())),
            };
            let state = match link {
                Link::Connected => format!("{} ({})", txt("Conectada"), tv.ip),
                Link::Waiting => format!("{} ({})", txt("Confirme na tela da TV"), tv.ip),
                Link::New => tv.ip.to_string(),
            };
            c.fill(Rect::new(x, y, w, 76.0), 12.0, PANEL);
            let width = c.width(label, 14.5, Face::Strong) + 36.0;
            let left = x + 66.0;
            let text = w - width - 100.0;
            c.tv(x + 34.0, y + 50.0, 32.0, if *link == Link::Connected { WHITE } else { SOFT });
            c.line(&tv.name, Rect::new(left, y + 16.0, text, 24.0), 17.0, Face::Strong, WHITE, Align::Left);
            let indent = if *link == Link::Waiting { 26.0 } else { 0.0 };
            if indent > 0.0 {
                self.waiting(c, left + 9.0, y + 49.0, 20.0);
            }
            c.line(&state, Rect::new(left + indent, y + 40.0, text - indent, 20.0), 13.5, Face::Text, SOFT, Align::Left);
            self.button(c, Rect::new(x + w - width - 16.0, y + 17.0, width, 42.0), label, 14.5, look, action);
            y += 85.0;
        }
        self.enter(c, 5.0);
        if let Some(name) = twin(view.tvs.iter().map(|(tv, _)| tv.name.as_str())) {
            y += c.block(&twin_note(name), x, y, w, 13.5, Face::Text, WHITE, Align::Left) + 10.0;
        }
        if view.tvs.is_empty() {
            let text = if view.searching { txt("Procurando TVs na rede") } else { txt("Nenhuma TV Roku encontrada.") };
            c.line(text, Rect::new(x, y + 4.0, w, 24.0), 15.0, Face::Text, SOFT, Align::Left);
            y += 34.0;
        }
        if !self.notice.is_empty() {
            let notice = self.notice.clone();
            let shown = self.ease(&format!("aviso {notice}"), 1.0, 0.0);
            c.fade *= shown;
            y += 14.0 + c.block(&notice, x, y + 14.0, w, 14.5, Face::Text, WHITE, Align::Left);
            self.enter(c, 5.0);
        } else {
            self.moves.retain(|key, _| !key.starts_with("aviso "));
        }
        y += 14.0;
        let label = txt("Minha TV não apareceu");
        let width = c.width(label, 14.0, Face::Strong);
        self.button(c, Rect::new(x, y, width, 32.0), label, 14.0, Look::Plain, Action::Manual);
        y += 36.0;
        let shown = self.ease("manual", f32::from(u8::from(self.manual)), 0.0);
        if shown > 0.0 {
            let top = y;
            c.fade *= shown;
            c.clip(Some(Rect::new(x - 8.0, y - 4.0, w + 16.0, self.manual_height * shown + 8.0)));
            y += c.block(txt("Ela precisa estar ligada e na mesma rede. Se mesmo assim não aparecer, digite o IP dela, que fica em Configurações, Rede, Sobre."), x, y, w, 13.5, Face::Text, SOFT, Align::Left) + 12.0;
            let typed = self.typed.clone();
            self.field(c, Rect::new(x, y, w - 122.0, 42.0), PANEL, &typed, "192.168.0.10", Action::Field);
            self.button(c, Rect::new(x + w - 110.0, y, 110.0, 42.0), txt("Conectar"), 14.5, Look::Filled, Action::ConnectTyped);
            c.clip(None);
            self.manual_height = y + 42.0 - top;
            y = top + self.manual_height * shown;
        }
        self.content = y + 30.0 + self.scroll;
    }

    /// Este computador de um lado, a TV do outro, e o que há entre eles.
    fn draw_link(&mut self, c: &mut Canvas, room: Rect, view: &View) {
        let connected: Vec<&str> = view.tvs.iter().filter(|(_, link)| *link == Link::Connected).map(|(tv, _)| tv.name.as_str()).collect();
        let name = match connected.as_slice() {
            [] => txt("Sua TV").into(),
            [one] => (*one).to_string(),
            many => fill("{} TVs", &[&many.len().to_string()]),
        };
        let (left, right) = (room.x + room.w * 0.245, room.x + room.w * 0.755);
        let foot = room.y + room.h / 2.0 + 12.0;
        let (from, to) = (left + 46.0, right - 46.0);
        let on = self.ease("ponte", f32::from(u8::from(!connected.is_empty())), 0.0);
        let color = mix(SOFT, WHITE, on);
        c.laptop(left, foot, 70.0, color);
        c.tv(right, foot, 70.0, color);
        let mut dash = from;
        while dash < to {
            c.fill(Rect::new(dash, foot - 26.0, 6.0f32.min(to - dash), 3.0), 1.5, EDGE);
            dash += 11.0;
        }
        if on > 0.0 {
            c.fill(Rect::new(from, foot - 26.0, (to - from) * on, 3.0), 1.5, AMBER);
        }
        let wide = room.w * 0.47;
        c.line(txt("Este computador"), Rect::new(left - wide / 2.0, foot + 14.0, wide, 22.0), 14.5, Face::Text, color, Align::Center);
        c.line(&name, Rect::new(right - wide / 2.0, foot + 14.0, wide, 22.0), 14.5, Face::Text, color, Align::Center);
    }

    /// O vídeo falhou: o motivo e o que fazer, sem a barra e os números, que pareceriam uma espera.
    fn draw_failure(&mut self, c: &mut Canvas, x: f32, y: f32, w: f32, name: &str, error: &str) -> f32 {
        let text = match error {
            "disk" => txt("Falta espaço em disco neste computador. Libere espaço e abra o vídeo de novo na TV."),
            "empty" => txt("Este torrent não tem vídeo. Na TV, escolha outra fonte."),
            "unsupported" => txt("Este tipo de torrent ainda não é aceito. Na TV, escolha outra fonte."),
            _ => txt("Este torrent falhou. Na TV, escolha outra fonte."),
        };
        let (left, inner) = (x + 20.0, w - 40.0);
        let tall = c.block(text, -9999.0, 0.0, inner - 34.0, 14.5, Face::Text, WHITE, Align::Left);
        let h = 58.0 + tall.max(24.0) + 78.0;
        c.fill(Rect::new(x, y, w, h), 12.0, PANEL);
        c.line(name, Rect::new(left, y + 16.0, inner, 30.0), 21.0, Face::Title, WHITE, Align::Left);
        let mark = Rect::new(left, y + 58.0, 22.0, 22.0);
        c.border(mark, 11.0, ALERT, 1.5);
        c.line("!", mark, 14.5, Face::Strong, ALERT, Align::Center);
        c.block(text, left + 34.0, y + 59.0, inner - 34.0, 14.5, Face::Text, WHITE, Align::Left);
        let label = txt("Limpar");
        let width = c.width(label, 14.5, Face::Strong) + 36.0;
        self.button(c, Rect::new(left, y + h - 58.0, width, 38.0), label, 14.5, Look::Outline, Action::CloseVideo);
        h
    }

    fn draw_video(&mut self, c: &mut Canvas, x: f32, y: f32, w: f32, video: &Stats) -> f32 {
        if let Some(error) = video.error {
            return self.draw_failure(c, x, y, w, video_name(video), error);
        }
        let mut done = size(video.downloaded);
        if video.size > 0 {
            done = fill("{} de {}", &[&done, &size(video.size)]);
        }
        let peers = if video.peers == 1 { txt("conexão") } else { txt("conexões") };
        let speed = format!("{} MB/s", decimal(video.speed as f64 / 1_048_576.0));
        for (at, value, label) in [(0.0, speed, txt("velocidade")), (0.32, video.peers.to_string(), peers), (0.56, done, txt("baixado"))] {
            let area = Rect::new(x + w * at, y, w * 0.44, 30.0);
            c.line(&value, area, 22.0, Face::Strong, WHITE, Align::Left);
            c.line(label, Rect { y: y + 30.0, h: 20.0, ..area }, 14.0, Face::Text, SOFT, Align::Left);
        }
        // Uma coluna por medida; a última é a de agora.
        let most = self.speeds.iter().copied().max().unwrap_or(0).max(1) as f32;
        let step = (w + 3.0) / SPEEDS as f32;
        for at in 0..SPEEDS {
            let speed = (at + self.speeds.len()).checked_sub(SPEEDS).map_or(0, |i| self.speeds[i]);
            let tall = (speed as f32 / most * 80.0).max(2.0);
            c.fill(Rect::new(x + step * at as f32, y + 146.0 - tall, step - 3.0, tall), 0.0, AMBER);
        }
        let bar = Rect::new(x, y + 162.0, w, 6.0);
        c.fill(bar, 3.0, RAISED);
        let filled = self.ease(&format!("barra {}", video.name), video.percent as f32 / 100.0, 0.0);
        if filled > 0.0 {
            c.fill(Rect { w: bar.w * filled, ..bar }, 3.0, WHITE);
        }
        let label = txt("Parar e apagar");
        let wide = c.width(label, 15.0, Face::Strong) + 40.0;
        self.button(c, Rect::new(x, y + 186.0, wide, 44.0), label, 15.0, Look::Outline, Action::CloseVideo);
        230.0
    }
}

fn video_name(video: &Stats) -> &str {
    [&video.title, &video.name].into_iter().find(|t| !t.is_empty()).map_or(txt("Vídeo da TV"), String::as_str)
}

/// Em que pé está o vídeo, em uma frase.
fn progress(video: &Stats) -> String {
    match video.state {
        "searching" => txt("Procurando quem tem o arquivo").into(),
        "ready" => txt("Tocando ou pronto para tocar").into(),
        _ => fill("{}% do começo", &[&video.percent.to_string()]),
    }
}

fn size(bytes: u64) -> String {
    let megas = bytes as f64 / 1_048_576.0;
    if megas < 1024.0 { format!("{megas:.0} MB") } else { format!("{} GB", decimal(megas / 1024.0)) }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn repeated_names_are_noticed() {
        assert_eq!(twin(["Sala", "Quarto"].into_iter()), None);
        assert_eq!(twin(["Sala", "Quarto", "sala "].into_iter()), Some("sala "));
    }

    #[test]
    fn long_texts_are_cut_in_a_few_measures() {
        let text = "é".repeat(2000);
        let mut measures = 0;
        let shown = tail_that_fits(&text, |part| {
            measures += 1;
            part.chars().count() <= 37
        });
        assert_eq!(shown.chars().count(), 37);
        assert!(measures <= 13, "{measures}");
        assert_eq!(tail_that_fits("abc", |_| true), "abc");
        assert_eq!(tail_that_fits("abc", |part| part.is_empty()), "");
    }
}
