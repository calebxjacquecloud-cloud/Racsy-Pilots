import { StrictMode } from 'react';
import { createRoot } from 'react-dom/client';
import { CrashScreen, ErrorBoundary } from './components/CrashScreen';
import '@fontsource/yellowtail';
import '@fontsource/bebas-neue';
import '@fontsource/bowlby-one';
import './index.css';
import { BRAND, BRAND_PROBLEM } from './brand';

// This bar's colors (src/brands.ts) over the defaults in index.css.
for (const [name, value] of Object.entries(BRAND.colors)) document.documentElement.style.setProperty(`--color-${name}`, value);

const root = createRoot(document.getElementById('root')!);

// Load the app dynamically so that even a crash while starting up shows a
// readable message instead of a blank page.
import('./App')
  .then(async ({ App }) => {
    const { configProblem: dataProblem } = await import('./data');
    const configProblem = BRAND_PROBLEM ?? dataProblem;
    root.render(
      <StrictMode>
        {configProblem ? (
          <CrashScreen title="Setup problem" message={configProblem} setup />
        ) : (
          <ErrorBoundary>
            <App />
          </ErrorBoundary>
        )}
      </StrictMode>,
    );
  })
  .catch((e: unknown) => {
    root.render(<CrashScreen title="The app couldn't start" message={e instanceof Error ? e.message : String(e)} />);
  });
