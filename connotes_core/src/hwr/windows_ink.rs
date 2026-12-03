use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::{mpsc, OnceLock};
use windows::core::implement;
use windows::Foundation::Collections::{IIterable, IIterable_Impl, IIterator, IIterator_Impl};
use windows::Foundation::Point;
use windows::UI::Input::Inking::{
    InkRecognitionTarget, InkRecognizerContainer, InkStrokeBuilder, InkStrokeContainer,
};
use windows::Win32::System::WinRT::{RoInitialize, RO_INIT_MULTITHREADED};

#[implement(IIterable<Point>)]
struct PointIterable(Vec<Point>);

impl IIterable_Impl<Point> for PointIterable_Impl {
    fn First(&self) -> windows::core::Result<IIterator<Point>> {
        Ok(PointIterator {
            pts: self.0.clone(),
            idx: AtomicUsize::new(0),
        }
        .into())
    }
}

#[implement(IIterator<Point>)]
struct PointIterator {
    pts: Vec<Point>,
    idx: AtomicUsize,
}

impl IIterator_Impl<Point> for PointIterator_Impl {
    fn Current(&self) -> windows::core::Result<Point> {
        let i = self.idx.load(Ordering::Relaxed);
        self.pts
            .get(i)
            .copied()
            .ok_or_else(|| windows::core::Error::new(windows::core::HRESULT(-2147483637), "E_BOUNDS"))
    }

    fn HasCurrent(&self) -> windows::core::Result<bool> {
        Ok(self.idx.load(Ordering::Relaxed) < self.pts.len())
    }

    fn MoveNext(&self) -> windows::core::Result<bool> {
        let prev = self.idx.fetch_add(1, Ordering::Relaxed);
        Ok(prev + 1 < self.pts.len())
    }

    fn GetMany(&self, items: &mut [Point]) -> windows::core::Result<u32> {
        let start = self.idx.load(Ordering::Relaxed);
        let avail = self.pts.len().saturating_sub(start);
        let count = avail.min(items.len());
        items[..count].copy_from_slice(&self.pts[start..start + count]);
        self.idx.store(start + count, Ordering::Relaxed);
        Ok(count as u32)
    }
}

enum WinInkCmd {
    CheckAvailability(mpsc::Sender<bool>),
    Recognize {
        strokes: Vec<Vec<[f32; 2]>>,
        reply: mpsc::Sender<Option<Vec<String>>>,
    },
}

struct WinInkWorker {
    tx: mpsc::Sender<WinInkCmd>,
}

static WIN_INK_WORKER: OnceLock<WinInkWorker> = OnceLock::new();

fn worker() -> &'static WinInkWorker {
    WIN_INK_WORKER.get_or_init(|| {
        let (tx, rx) = mpsc::channel::<WinInkCmd>();
        std::thread::Builder::new()
            .name("connotes_winrt_ink_mta".to_string())
            .spawn(move || {
                // Inicializa o apartamento MTA apenas nesta thread dedicada (nunca na thread STA da UI Flutter!)
                unsafe {
                    let _ = RoInitialize(RO_INIT_MULTITHREADED);
                }

                let container = InkRecognizerContainer::new().ok();
                let builder = InkStrokeBuilder::new().ok();

                while let Ok(cmd) = rx.recv() {
                    match cmd {
                        WinInkCmd::CheckAvailability(reply) => {
                            let ok = container
                                .as_ref()
                                .and_then(|c| c.GetRecognizers().ok())
                                .and_then(|recs| recs.Size().ok())
                                .map(|sz| sz > 0)
                                .unwrap_or(false);
                            let _ = reply.send(ok);
                        }
                        WinInkCmd::Recognize { strokes, reply } => {
                            let res = recognize_on_mta_thread(
                                container.as_ref(),
                                builder.as_ref(),
                                &strokes,
                            );
                            let _ = reply.send(res);
                        }
                    }
                }
            })
            .expect("Falha ao iniciar worker MTA do Windows Ink");
        WinInkWorker { tx }
    })
}

fn recognize_on_mta_thread(
    container: Option<&InkRecognizerContainer>,
    builder: Option<&InkStrokeBuilder>,
    strokes: &[Vec<[f32; 2]>],
) -> Option<Vec<String>> {
    let container = container?;
    let builder = builder?;
    if strokes.is_empty() {
        return None;
    }

    let recognizers = container.GetRecognizers().ok()?;
    if recognizers.Size().ok()? == 0 {
        return None;
    }

    let stroke_container = InkStrokeContainer::new().ok()?;
    let mut added_any = false;

    for raw_stroke in strokes {
        if raw_stroke.is_empty() {
            continue;
        }
        let mut pts: Vec<Point> = Vec::with_capacity(raw_stroke.len());
        for pt in raw_stroke {
            if !pt[0].is_finite() || !pt[1].is_finite() {
                continue;
            }
            pts.push(Point { X: pt[0], Y: pt[1] });
        }
        if pts.is_empty() {
            continue;
        }
        let iterable: IIterable<Point> = PointIterable(pts).into();
        if let Ok(ink_stroke) = builder.CreateStroke(&iterable) {
            let _: Result<(), _> = stroke_container.AddStroke(&ink_stroke);
            added_any = true;
        }
    }

    if !added_any {
        return None;
    }

    let async_op = container
        .RecognizeAsync(&stroke_container, InkRecognitionTarget::All)
        .ok()?;
    let results = async_op.get().ok()?;
    let count = results.Size().ok()?;
    if count == 0 {
        return None;
    }

    let mut words: Vec<String> = Vec::with_capacity(count as usize);
    let mut alt_second: Vec<String> = Vec::new();
    for i in 0..count {
        if let Ok(item) = results.GetAt(i) {
            if let Ok(candidates) = item.GetTextCandidates() {
                if let Ok(cand_len) = candidates.Size() {
                    if cand_len > 0 {
                        if let Ok(first) = candidates.GetAt(0) {
                            words.push(first.to_string_lossy());
                        }
                        if cand_len > 1 {
                            if let Ok(second) = candidates.GetAt(1) {
                                alt_second.push(second.to_string_lossy());
                            }
                        }
                    }
                }
            }
        }
    }

    if words.is_empty() {
        return None;
    }

    let primary = words.join(" ").trim().to_string();
    if primary.is_empty() {
        return None;
    }
    let mut out = vec![primary];
    if !alt_second.is_empty() {
        let secondary = alt_second.join(" ").trim().to_string();
        if !secondary.is_empty() && secondary != out[0] {
            out.push(secondary);
        }
    }
    Some(out)
}

/// Retorna `true` se o Windows possui ao menos um Handwriting Recognizer instalado.
pub fn has_windows_ink() -> bool {
    let (reply_tx, reply_rx) = mpsc::channel();
    if worker().tx.send(WinInkCmd::CheckAvailability(reply_tx)).is_err() {
        return false;
    }
    reply_rx.recv().unwrap_or(false)
}

/// Reconhece traços manuscritos via WinRT `InkRecognizerContainer` na worker thread MTA.
pub fn recognize_strokes_winrt(strokes: &[Vec<[f32; 2]>]) -> Option<Vec<String>> {
    if strokes.is_empty() {
        return None;
    }
    let (reply_tx, reply_rx) = mpsc::channel();
    if worker()
        .tx
        .send(WinInkCmd::Recognize {
            strokes: strokes.to_vec(),
            reply: reply_tx,
        })
        .is_err()
    {
        return None;
    }
    reply_rx.recv().ok().flatten()
}
