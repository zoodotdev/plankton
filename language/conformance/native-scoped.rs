use plankton_rust::*;
use std::{cell::RefCell, rc::Rc};

pub mod generated {
    include!("../.lake/shared.rs");
}

mod host {
    use super::*;
    pub type Panel = String;
    pub type Panels = Vec<String>;
    pub struct Document(pub String);
    type DocumentRef = fn(&generated::Values) -> Rc<Document>;
    pub struct View(DocumentRef);
    #[allow(non_snake_case)]
    pub fn openDoc() -> HookResult<Rc<Document>> {
        Ok(Rc::new(Document("Sketch".into())))
    }
    pub fn attach(key: DocumentRef) -> HookResult<Rc<View>> {
        Ok(Rc::new(View(key)))
    }

    type Read = Rc<RefCell<generated::Values>>;
    fn panel<F: Facet<Input = Panel>>(
        label: &'static str,
        v: Rc<View>,
        read: Read,
        opts: BindingOptions,
    ) -> Binding {
        Binding::with_options::<F>(
            move || format!("{label}: {}", (v.0)(&read.borrow()).0),
            opts,
        )
    }
    pub fn page<F: Facet<Input = Panel>>(v: Rc<View>, read: Read, opts: BindingOptions) -> Binding {
        panel::<F>("Editor", v, read, opts)
    }
    pub fn headings<F: Facet<Input = Panel>>(
        v: Rc<View>,
        read: Read,
        opts: BindingOptions,
    ) -> Binding {
        panel::<F>("Outline", v, read, opts)
    }
    pub fn paint(_: &View, xs: Panels) -> String {
        xs.join(" | ")
    }

    pub struct Lease(String);
    pub type Stop = Box<dyn FnOnce() -> String>;
    impl Lease {
        pub fn start(&self, _: usize) -> (String, Stop) {
            let label = self.0.clone();
            (format!("+{label}"), Box::new(move || format!("-{label}")))
        }
    }
    pub fn connect(doc: &Document) -> Lease {
        Lease(doc.0.clone())
    }
    pub fn display(_: &View) -> Lease {
        Lease("view".into())
    }
    pub fn subscription(_: &str) -> Lease {
        Lease("watch".into())
    }
}

use generated::*;
fn main() -> HookResult {
    futures_lite::future::block_on(async {
        let original = version(Values::default(), |g| g.p_app, |_, items| items).await?;
        let hide = |name: &str, items| if name == "sidebar" { vec![] } else { items };
        let quiet = version(original.values(), |g| g.p_app, hide).await?;
        let mut edited = quiet.values();
        edited.p_paper = Some(Rc::new(host::Document("Assembly".into())));
        let renamed = version(edited, |g| g.p_app, hide).await?;
        let mut session = Session::default();
        for (view, graph) in [
            (0, Some(&original)),
            (1, Some(&quiet)),
            (1, Some(&renamed)),
            (0, None),
            (1, Some(&quiet)),
        ] {
            for event in session.publish(view, graph) {
                println!("{event}")
            }
        }
        for event in session.close() {
            println!("{event}")
        }
        assert!(session.close().is_empty());

        let histories: Vec<Vec<[usize; 4]>> =
            serde_json::from_str(include_str!("../.lake/shared-histories.json"))?;
        assert_eq!(histories.len(), 7776);
        for steps in histories {
            for [view, index, start, stop] in steps {
                let graph = [None, Some(&quiet), Some(&renamed)][index];
                let events = session.publish(view, graph);
                let docs: Vec<_> = events
                    .iter()
                    .filter(|s| {
                        matches!(
                            s.as_str(),
                            "+Sketch" | "-Sketch" | "+Assembly" | "-Assembly"
                        )
                    })
                    .cloned()
                    .collect();
                let mut expected = vec![];
                if start != 0 {
                    expected.push(["", "+Sketch", "+Assembly"][start]);
                }
                if stop != 0 {
                    expected.push(["", "-Sketch", "-Assembly"][stop]);
                }
                assert_eq!(docs, expected);
            }
            assert!(session.close().is_empty());
        }
        Ok(())
    })
}
