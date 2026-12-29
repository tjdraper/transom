package watching

// fileIn watches one file by its folder, which hears of a write once the file is closed.
func (w *Watcher) fileIn(folder, name string, tell func()) (stop func(), err error) {
	from, watching, err := w.watch(folder, watchedFor, func(_ uint32, changed string) {
		if changed == name || changed == "" {
			tell()
		}
	})
	if err != nil {
		return nil, err
	}
	return func() { w.unwatch(from, watching) }, nil
}
