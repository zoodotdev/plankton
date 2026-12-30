use plankton::{Binding, BindingOptions, Facet, Precedence, Registry, RegistryError};

struct Panels;

impl Facet for Panels {
    type Input = &'static str;
    type Output = Vec<Self::Input>;

    fn combine(values: Self::Output) -> Self::Output {
        values
    }
}

fn panel(title: &'static str, precedence: Precedence) -> Binding {
    Binding::with_options::<Panels>(
        move || title,
        BindingOptions {
            key: Some("sidebar".into()),
            precedence,
        },
    )
}

fn main() -> Result<(), RegistryError> {
    futures_lite::future::block_on(async {
        let mut app = Registry::new();
        for show_outline in [false, true, false] {
            let mut extensions = vec![panel("Help", Precedence::Default).into()];
            if show_outline {
                extensions.push(panel("Outline", Precedence::High).into());
            }
            app.configure(extensions).await?;
            println!("{}", app.get::<Panels>().join(", "));
        }
        app.dispose().await
    })
}
