package access

import "testing"

func TestOnlyTheFoldersMacOSAsksAboutAreGuards(t *testing.T) {
	tests := map[string]struct {
		path  string
		isMac bool
		want  bool
	}{
		"one macOS asks about":    {"/Users/sam/Documents", true, true},
		"a folder in it":          {"/Users/sam/Documents/shop", true, false},
		"the home folder":         {"/Users/sam", true, false},
		"another disk":            {"/Volumes/Disk", true, true},
		"the same name elsewhere": {"/Users/sam/shop/Documents", true, false},
		"on Linux":                {"/Users/sam/Documents", false, false},
	}
	for name, test := range tests {
		t.Run(name, func(t *testing.T) {
			// Arrange
			reached := New("/Users/sam")
			reached.IsMac = test.isMac

			// Act
			got := reached.IsGuard(test.path)

			// Assert
			if got != test.want {
				t.Errorf("got %v", got)
			}
		})
	}
}
