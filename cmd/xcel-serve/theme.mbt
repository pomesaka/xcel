///|
/// ui-design の luma のテーマ（明と暗）の CSS。theme/ の CSS から scripts/gen-theme.sh が作る。手で直さない。
let theme_css : String =
  #|/* Luma palette and reading/control metrics, adapted to the shared token contract.
  #| * Status/chart roles complete the toolkit; application-specific colors stay out.
  #| * State fills derive from the base colors so same-element service overrides propagate. */
  #|[data-theme="luma-light"] {
  #|  color-scheme: light;
  #|
  #|  /* Semantic color roles */
  #|  --background: #f4f0e8;
  #|  --foreground: #18302b;
  #|  --card: #fbf9f3;
  #|  --card-foreground: #18302b;
  #|  --primary: #18302b;
  #|  --primary-foreground: #fbf9f3;
  #|  --secondary: #dbe8dc;
  #|  --secondary-foreground: #18302b;
  #|  --muted: #e7eee5;
  #|  --muted-foreground: #546f68;
  #|  --accent: #dbe8dc;
  #|  --accent-foreground: #18302b;
  #|  --border: #b8c8bd;
  #|  /* Deepen the app's input/ring tones for 3:1 against the paper surfaces. */
  #|  --input: #748b7e;
  #|  --ring: #c36c3f;
  #|  --destructive: #9a4c35;
  #|  --destructive-foreground: #ffffff;
  #|  --reading-secondary: #4d665f;
  #|  --control-foreground: #31594f;
  #|  --popover: var(--card);
  #|  --popover-foreground: var(--card-foreground);
  #|  --primary-hover: color-mix(in srgb, var(--primary) 92%, var(--background));
  #|  --primary-pressed: color-mix(in srgb, var(--primary) 84%, var(--background));
  #|  --secondary-hover: color-mix(in srgb, var(--secondary) 94%, var(--secondary-foreground));
  #|  --secondary-pressed: color-mix(in srgb, var(--secondary) 88%, var(--secondary-foreground));
  #|  --destructive-hover: color-mix(in srgb, var(--destructive) 90%, var(--foreground));
  #|  --destructive-pressed: color-mix(in srgb, var(--destructive) 80%, var(--foreground));
  #|  /* Low-emphasis destructive pair, for actions repeated on many rows. */
  #|  --destructive-subtle: color-mix(in srgb, var(--destructive) 14%, var(--background));
  #|  --destructive-subtle-foreground: color-mix(in srgb, var(--destructive) 85%, var(--foreground));
  #|  --selected: color-mix(in srgb, var(--selected-border) 8%, transparent);
  #|  --selected-foreground: var(--foreground);
  #|  --sidebar: var(--card);
  #|  --sidebar-foreground: var(--card-foreground);
  #|  --sidebar-primary: var(--primary);
  #|  --sidebar-primary-foreground: var(--primary-foreground);
  #|  --sidebar-accent: var(--accent);
  #|  --sidebar-accent-foreground: var(--accent-foreground);
  #|  --sidebar-border: var(--border);
  #|  --sidebar-ring: var(--ring);
  #|  /* Top navigation bar on the deep green, like the app's own header. */
  #|  --header: var(--primary);
  #|  --header-foreground: var(--primary-foreground);
  #|  --header-muted-foreground: color-mix(in srgb, var(--header-foreground) 72%, var(--header));
  #|  --header-accent: color-mix(in srgb, var(--header-foreground) 14%, var(--header));
  #|  --header-accent-foreground: var(--header-foreground);
  #|  --header-border: color-mix(in srgb, var(--header-foreground) 18%, var(--header));
  #|  --material-shadow: color-mix(in srgb, var(--background) 30%, black);
  #|  --selected-border: #0069d9;
  #|  --success: #2f6245;
  #|  --success-foreground: var(--card);
  #|  --warning: #855716;
  #|  --warning-foreground: var(--card);
  #|  --info: #0062bd;
  #|  --info-foreground: var(--card);
  #|  --chart-1: #0069d9;
  #|  --chart-2: #347653;
  #|  --chart-3: #8d4d7b;
  #|  --chart-4: #946700;
  #|  --chart-5: #b64a37;
  #|  /* font */
  #|  --font-sans: ui-sans-serif, system-ui, sans-serif;
  #|  --font-serif: ui-serif, Georgia, Cambria, "Times New Roman", Times, serif;
  #|  --font-mono: ui-monospace, SFMono-Regular, Menlo, Monaco, Consolas, "Liberation Mono", "Courier New", monospace;
  #|  --font-body: var(--font-serif);
  #|  --font-heading: var(--font-serif);
  #|  --font-control: var(--font-sans);
  #|
  #|  /* typography */
  #|  --text-body: 0.9375rem;
  #|  --text-body-line-height: 1.5;
  #|  --text-detail: 1rem;
  #|  --text-detail-line-height: 1.6;
  #|  --text-reading: 1.125rem;
  #|  --text-reading-line-height: 1.75rem;
  #|  /* 13px: 12px read too small for secondary lines such as emails and metadata. */
  #|  --text-caption: 0.8125rem;
  #|  --text-caption-line-height: 1.25rem;
  #|  --text-action: 0.8125rem;
  #|  --text-action-line-height: 1.25rem;
  #|  --text-heading: 1.5rem;
  #|  --text-heading-line-height: 1.3;
  #|  --text-section: 1.125rem;
  #|  --text-section-line-height: 1.5;
  #|  --weight-body: 400;
  #|  --weight-heading: 500;
  #|  --weight-control: 500;
  #|
  #|  /* spacing */
  #|  --space-1: 0.25rem;
  #|  --space-2: 0.5rem;
  #|  --space-3: 0.75rem;
  #|  --space-4: 1rem;
  #|  --space-6: 1.5rem;
  #|  --space-8: 2rem;
  #|  --space-12: 3rem;
  #|  --inset-panel: 1.25rem;
  #|  --inset-reading: 0.75rem;
  #|  --control-height: 2.75rem;
  #|  --control-hit-size: 2.75rem;
  #|  --icon-size: 1.25rem;
  #|  --icon-size-action: 1.125rem;
  #|
  #|  /* shape */
  #|  --radius: 0.5rem;
  #|  --radius-field: calc(var(--radius) * 0.75);
  #|  --radius-card: var(--radius);
  #|  --radius-dialog: calc(var(--radius) * 2);
  #|  --radius-drawer: calc(var(--radius) * 3);
  #|  --radius-full: 9999px;
  #|  --shadow-sm: 0 1px 2px color-mix(in srgb, var(--material-shadow) 12%, transparent);
  #|  --shadow-md: 0 2px 4px color-mix(in srgb, var(--material-shadow) 10%, transparent), 0 8px 20px -8px color-mix(in srgb, var(--material-shadow) 22%, transparent);
  #|  --shadow-lg: 0 4px 8px color-mix(in srgb, var(--material-shadow) 12%, transparent), 0 16px 40px -12px color-mix(in srgb, var(--material-shadow) 28%, transparent);
  #|
  #|  /* interaction */
  #|  --disabled-opacity: 0.5;
  #|  --press-depth: 1px;
  #|  --focus-outline-width: 2px;
  #|  --focus-outline-offset: 3px;
  #|
  #|  /* motion */
  #|  --duration-press: 0ms;
  #|  --duration-release: 160ms;
  #|  --duration-standard: 150ms;
  #|  --duration-expand: 200ms;
  #|  --ease-standard: cubic-bezier(0.4, 0, 0.2, 1);
  #|  --ease-release: ease-out;}
  #|/* Luma palette and reading/control metrics, adapted to the shared token contract.
  #| * Status/chart roles complete the toolkit; application-specific colors stay out.
  #| * State fills derive from the base colors so same-element service overrides propagate. */
  #|[data-theme="luma-dark"] {
  #|  color-scheme: dark;
  #|
  #|  /* Semantic color roles */
  #|  --background: #1c302a;
  #|  --foreground: #e4ece3;
  #|  --card: #243c33;
  #|  --card-foreground: #e4ece3;
  #|  --primary: #e4ece3;
  #|  --primary-foreground: #1c302a;
  #|  --secondary: #294338;
  #|  --secondary-foreground: #e4ece3;
  #|  --muted: #253d33;
  #|  --muted-foreground: #b3c7b9;
  #|  --accent: #355244;
  #|  --accent-foreground: #e4ece3;
  #|  --border: #6f8978;
  #|  --input: #8da997;
  #|  --ring: #e4a276;
  #|  --destructive: #f49179;
  #|  --destructive-foreground: #1c302a;
  #|  --reading-secondary: #b3c7b9;
  #|  --control-foreground: #c2d6c8;
  #|  --popover: var(--card);
  #|  --popover-foreground: var(--card-foreground);
  #|  --primary-hover: color-mix(in srgb, var(--primary) 92%, var(--background));
  #|  --primary-pressed: color-mix(in srgb, var(--primary) 84%, var(--background));
  #|  --secondary-hover: color-mix(in srgb, var(--secondary) 94%, var(--secondary-foreground));
  #|  --secondary-pressed: color-mix(in srgb, var(--secondary) 88%, var(--secondary-foreground));
  #|  --destructive-hover: color-mix(in srgb, var(--destructive) 90%, var(--foreground));
  #|  --destructive-pressed: color-mix(in srgb, var(--destructive) 80%, var(--foreground));
  #|  /* Low-emphasis destructive pair, for actions repeated on many rows. */
  #|  --destructive-subtle: color-mix(in srgb, var(--destructive) 14%, var(--background));
  #|  --destructive-subtle-foreground: var(--destructive);
  #|  --selected: color-mix(in srgb, var(--selected-border) 8%, transparent);
  #|  --selected-foreground: var(--foreground);
  #|  --sidebar: var(--card);
  #|  --sidebar-foreground: var(--card-foreground);
  #|  --sidebar-primary: var(--primary);
  #|  --sidebar-primary-foreground: var(--primary-foreground);
  #|  --sidebar-accent: var(--accent);
  #|  --sidebar-accent-foreground: var(--accent-foreground);
  #|  --sidebar-border: var(--border);
  #|  --sidebar-ring: var(--ring);
  #|  /* Top navigation bar on the raised surface. */
  #|  --header: var(--card);
  #|  --header-foreground: var(--card-foreground);
  #|  --header-muted-foreground: color-mix(in srgb, var(--header-foreground) 72%, var(--header));
  #|  --header-accent: var(--accent);
  #|  --header-accent-foreground: var(--accent-foreground);
  #|  --header-border: var(--border);
  #|  --material-shadow: color-mix(in srgb, var(--background) 30%, black);
  #|  --selected-border: #66b4ff;
  #|  --success: #93cfaa;
  #|  --success-foreground: var(--background);
  #|  --warning: #e8c16e;
  #|  --warning-foreground: var(--background);
  #|  --info: #77baff;
  #|  --info-foreground: var(--background);
  #|  --chart-1: #66b4ff;
  #|  --chart-2: #84c79b;
  #|  --chart-3: #e79bcf;
  #|  --chart-4: #e8c16e;
  #|  --chart-5: #f39b83;
  #|  /* font */
  #|  --font-sans: ui-sans-serif, system-ui, sans-serif;
  #|  --font-serif: ui-serif, Georgia, Cambria, "Times New Roman", Times, serif;
  #|  --font-mono: ui-monospace, SFMono-Regular, Menlo, Monaco, Consolas, "Liberation Mono", "Courier New", monospace;
  #|  --font-body: var(--font-serif);
  #|  --font-heading: var(--font-serif);
  #|  --font-control: var(--font-sans);
  #|
  #|  /* typography */
  #|  --text-body: 0.9375rem;
  #|  --text-body-line-height: 1.5;
  #|  --text-detail: 1rem;
  #|  --text-detail-line-height: 1.6;
  #|  --text-reading: 1.125rem;
  #|  --text-reading-line-height: 1.75rem;
  #|  /* 13px: 12px read too small for secondary lines such as emails and metadata. */
  #|  --text-caption: 0.8125rem;
  #|  --text-caption-line-height: 1.25rem;
  #|  --text-action: 0.8125rem;
  #|  --text-action-line-height: 1.25rem;
  #|  --text-heading: 1.5rem;
  #|  --text-heading-line-height: 1.3;
  #|  --text-section: 1.125rem;
  #|  --text-section-line-height: 1.5;
  #|  --weight-body: 400;
  #|  --weight-heading: 500;
  #|  --weight-control: 500;
  #|
  #|  /* spacing */
  #|  --space-1: 0.25rem;
  #|  --space-2: 0.5rem;
  #|  --space-3: 0.75rem;
  #|  --space-4: 1rem;
  #|  --space-6: 1.5rem;
  #|  --space-8: 2rem;
  #|  --space-12: 3rem;
  #|  --inset-panel: 1.25rem;
  #|  --inset-reading: 0.75rem;
  #|  --control-height: 2.75rem;
  #|  --control-hit-size: 2.75rem;
  #|  --icon-size: 1.25rem;
  #|  --icon-size-action: 1.125rem;
  #|
  #|  /* shape */
  #|  --radius: 0.5rem;
  #|  --radius-field: calc(var(--radius) * 0.75);
  #|  --radius-card: var(--radius);
  #|  --radius-dialog: calc(var(--radius) * 2);
  #|  --radius-drawer: calc(var(--radius) * 3);
  #|  --radius-full: 9999px;
  #|  --shadow-sm: 0 1px 2px color-mix(in srgb, var(--material-shadow) 12%, transparent);
  #|  --shadow-md: 0 2px 4px color-mix(in srgb, var(--material-shadow) 10%, transparent), 0 8px 20px -8px color-mix(in srgb, var(--material-shadow) 22%, transparent);
  #|  --shadow-lg: 0 4px 8px color-mix(in srgb, var(--material-shadow) 12%, transparent), 0 16px 40px -12px color-mix(in srgb, var(--material-shadow) 28%, transparent);
  #|
  #|  /* interaction */
  #|  --disabled-opacity: 0.5;
  #|  --press-depth: 1px;
  #|  --focus-outline-width: 2px;
  #|  --focus-outline-offset: 3px;
  #|
  #|  /* motion */
  #|  --duration-press: 0ms;
  #|  --duration-release: 160ms;
  #|  --duration-standard: 150ms;
  #|  --duration-expand: 200ms;
  #|  --ease-standard: cubic-bezier(0.4, 0, 0.2, 1);
  #|  --ease-release: ease-out;}
