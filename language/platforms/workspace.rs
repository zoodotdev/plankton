use plankton_rust::*;
use std::{cell::RefCell, rc::Rc};

pub mod generated {
    include!("generated.inc");
}

mod host {
    use super::*;

    pub type Panel = String;
    pub type Panels = Vec<Panel>;

    pub struct Document {
        pub frames: Rc<RefCell<Vec<String>>>,
        pub title: Signal<String>,
    }
    pub struct View(Rc<Document>);

    #[allow(non_snake_case)]
    pub fn openDoc() -> HookResult<Rc<Document>> {
        Ok(Rc::new(Document {
            frames: Rc::default(),
            title: Signal::new("Sketch".into()),
        }))
    }

    pub fn attach(doc: Rc<Document>) -> HookResult<Rc<View>> {
        Ok(Rc::new(View(doc)))
    }

    fn panel<F: Facet<Input = Panel>>(
        v: Rc<View>,
        options: BindingOptions,
        label: &'static str,
    ) -> Binding {
        let title = v.0.title.read_only();
        let input = title.clone();
        Binding::with_options::<F>(move || format!("{label}: {}", input.get()), options)
            .depending_on(&title)
    }

    pub fn page<F: Facet<Input = Panel>>(v: Rc<View>, opts: BindingOptions) -> Binding {
        panel::<F>(v, opts, "Editor")
    }

    pub fn headings<F: Facet<Input = Panel>>(v: Rc<View>, opts: BindingOptions) -> Binding {
        panel::<F>(v, opts, "Outline")
    }

    pub fn help<F: Facet<Input = Panel>>(opts: BindingOptions) -> Binding {
        Binding::with_options::<F>(|| "Help".into(), opts)
    }

    pub fn paint(
        v: Rc<View>,
        panels: Observation<Panels>,
    ) -> HookResult<impl FnOnce() -> HookResult> {
        let subscription =
            panels.subscribe(move |xs| v.0.frames.borrow_mut().push(xs.join(" | ")))?;
        Ok(move || {
            drop(subscription);
            Ok(())
        })
    }
}

fn main() -> HookResult {
    futures_lite::future::block_on(async {
        let g = generated::graph();
        let mut registry = Registry::new();
        registry.configure(g.p_app).await?;
        let doc = registry.required::<generated::Pediting>()?;
        let frames = doc.call(|doc| doc.frames.clone())?;
        registry.replace(&g.p_sidebar, g.p_quiet).await?;
        doc.call(|doc| doc.title.set("Assembly".into()))?;
        registry.replace(&g.p_sidebar, g.p_loud).await?;
        registry
            .required::<generated::Pediting>()?
            .call(|doc| assert!(Rc::ptr_eq(&doc.frames, &frames)))?;
        registry.dispose().await?;
        doc.call(|doc| doc.title.set("Closed".into()))?;
        println!("{}", frames.borrow().join("\n"));
        Ok(())
    })
}
