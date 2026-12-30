use plankton_rust::{Dependencies, Factory, Instance, Registry, slot};
use std::{cell::RefCell, rc::Rc};

#[test]
fn failed_start_does_not_pin_a_retry_and_duplicate_roots_release_once() {
    futures_lite::future::block_on(async {
        let trace = Rc::new(RefCell::new(Vec::new()));
        let events = trace.clone();
        let feed = Factory::new(Dependencies::none(), move |(), _| {
            let events = events.clone();
            Ok(Instance::new(()).on_start_with_cleanup(move || {
                events.borrow_mut().push("start");
                if events.borrow().len() == 1 {
                    return Err("offline".into());
                }
                let events = events.clone();
                Ok(move || {
                    events.borrow_mut().push("stop");
                    Ok(())
                })
            }))
        });
        let mut a = Registry::new();
        let mut b = Registry::new();
        assert!(a.configure(vec![feed.clone().into()]).await.is_err());
        b.configure(vec![feed.clone().into(), feed.clone().into()])
            .await
            .unwrap();
        assert_eq!(*trace.borrow(), ["start", "start"]);
        b.configure(vec![]).await.unwrap();
        assert_eq!(*trace.borrow(), ["start", "start", "stop"]);
        b.configure(vec![feed.into()]).await.unwrap();
        a.dispose().await.unwrap();
        b.dispose().await.unwrap();
        assert_eq!(*trace.borrow(), ["start", "start", "stop", "start", "stop"]);
    });
}

#[test]
fn simultaneous_handoff_does_not_restart_the_common_dependency() {
    futures_lite::future::block_on(async {
        let trace = Rc::new(RefCell::new(Vec::new()));
        let events = trace.clone();
        let feed = Factory::new(Dependencies::none(), move |(), _| {
            let events = events.clone();
            Ok(Instance::new(()).on_start_with_cleanup(move || {
                events.borrow_mut().push("start");
                Ok(move || {
                    events.borrow_mut().push("stop");
                    Ok(())
                })
            }))
        });
        let board = || Factory::new(feed.dependency("feed"), |_, _| Ok(Instance::new(())));
        let root = slot(vec![board().into()]);
        let mut app = Registry::new();
        app.configure(vec![root.clone().into()]).await.unwrap();
        app.replace(&root, vec![board().into()]).await.unwrap();
        assert_eq!(*trace.borrow(), ["start"]);
        app.replace(&root, vec![]).await.unwrap();
        assert_eq!(*trace.borrow(), ["start", "stop"]);
    });
}

#[test]
fn dynamic_child_precedes_owner_even_when_registered_first() {
    futures_lite::future::block_on(async {
        for earlier in [false, true] {
            let trace = Rc::new(RefCell::new(Vec::new()));
            let events = trace.clone();
            let child = Factory::new(Dependencies::none(), move |(), _| {
                let events = events.clone();
                Ok(Instance::new(()).on_dispose(move || {
                    events.borrow_mut().push("child");
                    Ok(())
                }))
            });
            let events = trace.clone();
            let nested = child.clone();
            let parent = Factory::new(Dependencies::none(), move |(), _| {
                let events = events.clone();
                Ok(Instance::new(())
                    .with_children(vec![nested.clone().into()])
                    .on_dispose(move || {
                        events.borrow_mut().push("parent");
                        Ok(())
                    }))
            });
            let mut app = Registry::new();
            let roots = if earlier {
                vec![child.into(), parent.into()]
            } else {
                vec![parent.into()]
            };
            app.configure(roots).await.unwrap();
            app.dispose().await.unwrap();
            assert_eq!(*trace.borrow(), ["child", "parent"]);
        }
    });
}

#[test]
fn repairing_an_earlier_child_pulls_consumers_past_unrelated_roots() {
    futures_lite::future::block_on(async {
        let trace = Rc::new(RefCell::new(Vec::new()));
        let record = |name| {
            let events = trace.clone();
            move || {
                events.borrow_mut().push(name);
                Ok(())
            }
        };
        let leaf = |name| {
            let stop = record(name);
            Factory::new(Dependencies::none(), move |(), _| {
                Ok(Instance::new(()).on_dispose(stop.clone()))
            })
        };
        let child = leaf("child");
        let stop = record("consumer");
        let consumer = Factory::new(child.dependency("child"), move |_, _| {
            Ok(Instance::new(()).on_dispose(stop.clone()))
        });
        let nested = child.clone();
        let stop = record("owner");
        let owner = Factory::new(Dependencies::none(), move |(), _| {
            Ok(Instance::new(())
                .with_children(vec![nested.clone().into()])
                .on_dispose(stop.clone()))
        });
        let mut app = Registry::new();
        app.configure(vec![
            child.into(),
            consumer.into(),
            leaf("other").into(),
            owner.into(),
        ])
        .await
        .unwrap();
        app.dispose().await.unwrap();
        assert_eq!(*trace.borrow(), ["consumer", "child", "owner", "other"]);
    });
}

#[test]
fn replacement_across_cleanup_pages_keeps_unchanged_resources_live() {
    futures_lite::future::block_on(async {
        let events = Rc::new(RefCell::new(Vec::new()));
        let leaf = |id: i32| {
            let events = events.clone();
            Factory::new(Dependencies::none(), move |(), _| {
                let events = events.clone();
                Ok(Instance::new(()).on_start_with_cleanup(move || {
                    events.borrow_mut().push(id);
                    Ok(move || {
                        events.borrow_mut().push(-id);
                        Ok(())
                    })
                }))
            })
        };
        let mut items = (1..=190).map(|id| leaf(id).into()).collect::<Vec<_>>();
        let root = slot(items.clone());
        let mut registry = Registry::new();
        registry.configure(vec![root.clone().into()]).await.unwrap();
        events.borrow_mut().clear();
        items.splice(61..65, [leaf(201).into(), leaf(202).into()]);
        registry.replace(&root, items).await.unwrap();
        assert_eq!(*events.borrow(), [-65, -64, -63, -62, 201, 202]);
        events.borrow_mut().clear();
        registry.dispose().await.unwrap();
        assert_eq!(events.borrow().len(), 188);
        assert_eq!(&events.borrow()[123..128], [-67, -66, -202, -201, -61]);
    });
}
