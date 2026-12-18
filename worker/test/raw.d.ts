// Vite's `?raw` imports: a file's text, for tests that read a file outside
// the Worker (workerd can't read the disk).
declare module "*?raw" {
  const text: string;
  export default text;
}
