use plankton_rust::*;
use serde::Deserialize;
use std::{cell::RefCell, rc::Rc};

#[derive(Deserialize, Debug)]
struct Input {
    rank: usize,
    key: Option<String>,
    value: u32,
}
#[derive(Deserialize)]
struct Case {
    inputs: Vec<Input>,
    expected: Vec<u32>,
}
#[derive(Deserialize, Debug)]
struct Step {
    action: String,
    value: u32,
    expected: Vec<u32>,
}
#[derive(Deserialize)]
struct Cases {
    replacements: Vec<Replacement>,
    facets: Vec<Case>,
    traces: Vec<Vec<Step>>,
    subscription: bool,
}

struct Values;
impl Facet for Values {
    type Input = u32;
    type Output = Vec<u32>;
    fn combine(inputs: Vec<u32>) -> Vec<u32> {
        inputs
    }
}

async fn replay(steps: &[Step]) -> HookResult {
    let mut registry = Registry::new();
    let input = Signal::new(0u32);
    let notices = Rc::new(RefCell::new(Vec::new()));
    let output = notices.clone();
    let owner = Factory::new(Dependencies::none(), move |(), scope| {
        let current = scope.observe::<Values>();
        assert!(matches!(current.get(), Err(ObservationError::Acquiring)));
        let listener = output.clone();
        let cleanup = output.clone();
        Ok(Instance::new(()).on_start_with_cleanup(move || {
            let guard = current.subscribe(move |xs| listener.borrow_mut().extend(xs))?;
            Ok(move || {
                drop(guard);
                cleanup.borrow_mut().push(0);
                Ok(())
            })
        }))
    });
    let new_source = || -> Extension {
        let read = input.read_only();
        Binding::new::<Values>(move || read.get())
            .depending_on(&input)
            .into()
    };
    let mut source = new_source();
    registry.configure(vec![source.clone()]).await?;
    for step in steps {
        match step.action.as_str() {
            "mount" | "attach" => {
                if step.action == "mount" {
                    source = new_source();
                }
                input.set(step.value);
                registry
                    .configure(vec![source.clone(), owner.clone().into()])
                    .await?;
            }
            "change" => input.set(step.value),
            "remove" => registry.configure(vec![source.clone()]).await?,
            _ => panic!("unknown action"),
        }
        assert_eq!(notices.take(), step.expected, "{steps:?} at {step:?}");
    }
    registry.dispose().await?;
    assert!(notices.take().is_empty());
    Ok(())
}

fn main() -> HookResult {
    futures_lite::future::block_on(async {
        let cases: Cases = serde_json::from_slice(&std::fs::read(".lake/Rust.json")?)?;
        assert!(cases.subscription);
        replacements(&cases.replacements).await?;
        lifetimes().await?;
        let mut registry = Registry::new();
        use Precedence::*;
        let ranks = [Highest, High, Default, Low, Lowest];
        assert!(registry.get::<Values>().is_empty());
        for case in &cases.facets {
            let bindings = case
                .inputs
                .iter()
                .map(|x| {
                    let value = x.value;
                    Binding::with_options::<Values>(
                        move || value,
                        BindingOptions {
                            precedence: ranks[x.rank],
                            key: x.key.clone(),
                        },
                    )
                    .into()
                })
                .collect();
            registry.configure(bindings).await?;
            assert_eq!(registry.get::<Values>(), case.expected, "{:?}", case.inputs);
        }
        registry.dispose().await?;
        for steps in &cases.traces {
            replay(steps).await?;
        }
        println!(
            "Rust Signals passed {} facet cases and {} subscription traces",
            cases.facets.len(),
            cases.traces.len()
        );
        Ok(())
    })
}

#[derive(Deserialize)]
struct Replacement {
    children: Option<Vec<usize>>,
    revision: u32,
    labels: Vec<u32>,
    births: Vec<u32>,
    resolution: String,
}
struct Selected;
impl Service for Selected {
    type Capability = u32;
}
struct Views;
impl Facet for Views {
    type Input = (u32, u32);
    type Output = Vec<Self::Input>;
    fn combine(xs: Self::Output) -> Self::Output {
        xs
    }
}

async fn replacements(tests: &[Replacement]) -> HookResult {
    use std::cell::Cell;
    let mut graph = Registry::new();
    let area = slot(vec![]);
    let revision = Rc::new(Cell::new(0u32));
    let live = Rc::new(Cell::new(0u32));
    let resource = {
        let stamp = revision.clone();
        let count = live.clone();
        Factory::new(Dependencies::none(), move |(), _| {
            count.set(count.get() + 1);
            let active = count.clone();
            Ok(Instance::new(stamp.get()).on_dispose(move || {
                active.set(active.get() - 1);
                Ok(())
            }))
        })
    };
    let children = [1u32, 2].map(|label| {
        Factory::new(resource.dependency("birth"), move |birth, _| {
            Ok(Instance::new(()).with_children(vec![
                Binding::new::<Views>(move || (label, *birth)).into(),
                Binding::provide::<Selected>(Rc::new(label)).into(),
            ]))
        })
    });
    let broken: Factory<()> = Factory::new(Dependencies::none(), |(), _| {
        Err("failed acquisition".into())
    });
    graph.configure(vec![area.clone().into()]).await?;
    let projection = graph.observe::<Views>();
    let choice = graph.observe_service::<Selected>();
    for test in tests {
        revision.set(test.revision);
        match &test.children {
            None => {
                let error = graph
                    .replace(
                        &area,
                        vec![children[1].clone().into(), broken.clone().into()],
                    )
                    .await
                    .unwrap_err();
                assert!(error.to_string().contains("failed acquisition"), "{error}");
            }
            Some(ids) => {
                graph
                    .replace(
                        &area,
                        ids.iter()
                            .map(|i| children[*i - 1].clone().into())
                            .collect(),
                    )
                    .await?
            }
        }
        let (labels, births): (Vec<_>, Vec<_>) = projection.get()?.into_iter().unzip();
        assert_eq!(labels, test.labels);
        assert_eq!(births, test.births);
        assert_eq!(live.get(), u32::from(!labels.is_empty()));
        let status = match choice.get()? {
            Resolution::Ready(v) => v.call(|x| x.to_string())?,
            Resolution::Missing => "missing".to_string(),
            Resolution::Conflict(_) => "conflict".to_string(),
        };
        assert_eq!(status, test.resolution);
    }
    graph.dispose().await?;
    assert_eq!(live.get(), 0);
    Ok(())
}

#[derive(Deserialize, Debug)]
#[serde(rename_all = "camelCase")]
struct Lifetime {
    old: Vec<usize>,
    draft: Vec<usize>,
    success: bool,
    visible: Vec<u32>,
    rust_events: Vec<String>,
}

struct Mirror;
impl Facet for Mirror {
    type Input = u32;
    type Output = Vec<u32>;
    fn combine(xs: Vec<u32>) -> Vec<u32> {
        xs
    }
}

async fn lifetimes() -> HookResult {
    let cases: Vec<Lifetime> = serde_json::from_slice(&std::fs::read(".lake/lifetimes.json")?)?;
    assert_eq!(cases.len(), 128);
    for case in cases {
        let mut registry = Registry::new();
        let events = Rc::new(RefCell::new(Vec::new()));
        let children = [0u32, 1, 2].map(|id| {
            let log = events.clone();
            Factory::new(Dependencies::none(), move |(), _| {
                log.borrow_mut().push(format!("create({id})"));
                let start = log.clone();
                let dispose = log.clone();
                Ok(Instance::new(())
                    .with_children(vec![
                        Binding::new::<Values>(move || id).into(),
                        Binding::new::<Mirror>(move || id).into(),
                    ])
                    .on_start_with_cleanup(move || {
                        start.borrow_mut().push(format!("start({id})"));
                        Ok(move || {
                            start.borrow_mut().push(format!("stop({id})"));
                            Ok(())
                        })
                    })
                    .on_dispose(move || {
                        dispose.borrow_mut().push(format!("dispose({id})"));
                        Ok(())
                    }))
            })
        });
        let items = |ids: &[usize]| {
            ids.iter()
                .map(|&i| children[i].clone().into())
                .collect::<Vec<Extension>>()
        };
        let owner = slot(items(&case.old));
        registry.configure(vec![owner.clone().into()]).await?;
        events.borrow_mut().clear();
        let observer = events.clone();
        let other = registry.observe::<Mirror>();
        let subscription = registry.observe::<Values>().subscribe(move |xs| {
            let show = |values: Vec<u32>| {
                values
                    .iter()
                    .map(u32::to_string)
                    .collect::<Vec<_>>()
                    .join(",")
            };
            observer.borrow_mut().push(format!(
                "observe({})({})",
                show(xs),
                show(other.get().unwrap())
            ));
        })?;
        let mut draft = items(&case.draft);
        if !case.success {
            draft.push(
                Factory::<()>::new(Dependencies::none(), |(), _| Err("aborted".into())).into(),
            );
        }
        let result = registry.replace(&owner, draft).await;
        if case.success {
            result?;
        } else {
            assert!(result.unwrap_err().to_string().contains("aborted"));
        }
        assert_eq!(*events.borrow(), case.rust_events, "{case:?}");
        assert_eq!(registry.get::<Values>(), case.visible);
        assert_eq!(registry.get::<Mirror>(), case.visible);
        drop(subscription);
        registry.dispose().await?;
    }
    println!("Rust matched 128 lifecycle and deferred observation traces");
    Ok(())
}
