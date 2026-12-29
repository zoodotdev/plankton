use plankton_rust::*;

#[allow(dead_code, unused_imports)]
mod generated {
    include!("messaging.inc");
}

#[allow(non_snake_case)]
mod host {
    use plankton_rust::*;
    pub type Command = fn(&str) -> String;
    pub type Listener = fn(u32) -> String;

    pub fn localSave<F: Facet<Input = Command>>(opts: BindingOptions) -> Binding {
        Binding::with_options::<F>(|| |doc| format!("local-{doc}"), opts)
    }
    pub fn cloudSave<F: Facet<Input = Command>>(opts: BindingOptions) -> Binding {
        Binding::with_options::<F>(|| |doc| format!("cloud-{doc}"), opts)
    }
    pub fn revert<F: Facet<Input = Command>>(opts: BindingOptions) -> Binding {
        Binding::with_options::<F>(|| |doc| format!("undo-{doc}"), opts)
    }
    pub fn audit<F: Facet<Input = Listener>>(opts: BindingOptions) -> Binding {
        Binding::with_options::<F>(|| |rev| format!("audit-{rev}"), opts)
    }
    pub fn refresh<F: Facet<Input = Listener>>(opts: BindingOptions) -> Binding {
        Binding::with_options::<F>(|| |rev| format!("refresh-{rev}"), opts)
    }
}

fn sample(graph: &Registry) {
    let dispatch =
        |handler: Option<host::Command>| handler.map_or_else(|| "missing".into(), |f| f("A"));
    let publish = |revision| {
        graph
            .get::<generated::Pchanged>()
            .into_iter()
            .map(move |f| f(revision))
    };
    let mut results = vec![
        dispatch(graph.get::<generated::Psave>()),
        dispatch(graph.get::<generated::Pundo>()),
    ];
    results.extend(publish(7));
    results.extend(publish(7));
    println!("{}", results.join(" "));
}

fn main() -> HookResult {
    futures_lite::future::block_on(async {
        let g = generated::graph();
        let mut graph = Registry::new();
        graph.configure(g.p_app).await?;
        sample(&graph);
        graph.replace(&g.p_plugins, vec![]).await?;
        sample(&graph);
        graph.replace(&g.p_plugins, g.p_plugin).await?;
        sample(&graph);
        graph.configure(vec![]).await?;
        sample(&graph);
        graph.dispose().await?;
        Ok(())
    })
}
