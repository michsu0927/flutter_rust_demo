---
name: vuestic-ui
description: Vuestic UI Vue.js component library development reference. Use when building Vue.js applications with Vuestic UI components, styling, and theming.
---

# Vuestic UI

A modern Vue.js UI framework designed to be simple and customizable for applications of any type and scale.

**Documentation**: https://ui.vuestic.dev/

## Installation

### Quick Start (Recommended)

```bash
npm create vuestic@latest
```

Provides templates: Vuestic Admin, create-vue, and Nuxt.

### Manual Installation

```bash
npm install vuestic-ui
```

### Assets (Fonts & Icons)

Add to `index.html`:

```html
<link href="https://fonts.googleapis.com/css2?family=Source+Sans+Pro:ital,wght@0,400;1,700&display=swap" rel="stylesheet" />
<link href="https://fonts.googleapis.com/icon?family=Material+Icons" rel="stylesheet" />
```

Or in CSS:

```css
@import url("https://fonts.googleapis.com/css2?family=Source+Sans+Pro:ital,wght@0,400;1,700&display=swap");
@import url("https://fonts.googleapis.com/icon?family=Material+Icons");
```

### Entry Point Setup (`main.js`)

```javascript
import { createApp } from "vue";
import App from "./App.vue";
import { createVuestic } from "vuestic-ui";
import "vuestic-ui/css";

createApp(App)
  .use(createVuestic())
  .mount("#app");
```

### With Tailwind CSS

```javascript
// Instead of `import "vuestic-ui/css";`
import 'vuestic-ui/styles/essential.css';
import 'vuestic-ui/styles/typography.css';
```

---

## Color System

Vuestic UI provides a 14-color palette with light/dark presets.

### Accent Colors

| Name | CSS Variable | Default (Light) |
|------|--------------|-----------------|
| `primary` | `var(--va-primary)` | `#154EC1` |
| `secondary` | `var(--va-secondary)` | `#666E75` |
| `success` | `var(--va-success)` | `#3D9209` |
| `warning` | `var(--va-warning)` | `#FFD43A` |
| `danger` | `var(--va-danger)` | `#E42222` |
| `info` | `var(--va-info)` | `#158DE3` |

### Background Colors

| Name | CSS Variable | Default (Light) |
|------|--------------|-----------------|
| `backgroundPrimary` | `var(--va-background-primary)` | `#FFFFFF` |
| `backgroundSecondary` | `var(--va-background-secondary)` | `#FFFFFF` |
| `backgroundElement` | `var(--va-background-element)` | `#ECF0F1` |
| `backgroundBorder` | `var(--va-background-border)` | `#DEE5F2` |

### Text Colors

| Name | CSS Variable | Default (Light) |
|------|--------------|-----------------|
| `textPrimary` | `var(--va-text-primary)` | `#262824` |
| `textInverted` | `var(--va-text-inverted)` | `#FFFFFF` |

### Utility Colors

| Name | CSS Variable | Default |
|------|--------------|---------|
| `shadow` | `var(--va-shadow)` | `rgba(0, 0, 0, 0.12)` |
| `focus` | `var(--va-focus)` | `#49A8FF` |

### Auto Text Color Detection

Vuestic automatically chooses readable text color based on background. Uses threshold-based lightness detection.

Override with `onPrimary`, `onSuccess`, `onBackgroundPrimary`, etc.

### Customizing Colors

```javascript
import { createVuestic } from 'vuestic-ui';

createVuestic({
  config: {
    colors: {
      presets: {
        light: {
          primary: '#f0f0f0',
          myCoolColor: '#ff00ff',
          onMyCoolColor: '#ffffff',
        }
      }
    },
  },
});
```

### Theme Switching

```vue
<script setup>
import { useColors } from 'vuestic-ui';

const { applyPreset } = useColors();

const toggleTheme = () => {
  applyPreset('dark'); // or 'light'
};
</script>
```

### Using CSS Variables

```css
.my-component {
  background-color: var(--va-primary);
  color: var(--va-text-primary);
  border: 1px solid var(--va-background-border);
}
```

---

## UI Components

### Button (`va-button`)

```vue
<template>
  <!-- Basic -->
  <va-button>Click me</va-button>
  
  <!-- With Color -->
  <va-button color="primary">Primary</va-button>
  <va-button color="success">Success</va-button>
  <va-button color="danger">Danger</va-button>
  
  <!-- Sizes -->
  <va-button size="small">Small</va-button>
  <va-button size="medium">Medium</va-button>
  <va-button size="large">Large</va-button>
  
  <!-- Presets -->
  <va-button preset="secondary">Secondary</va-button>
  <va-button preset="plain">Plain</va-button>
  <va-button preset="plainOpacity">Plain Opacity</va-button>
  
  <!-- With Icons -->
  <va-button icon="home">Home</va-button>
  <va-button icon-right="arrow_forward">Next</va-button>
  
  <!-- States -->
  <va-button loading>Loading...</va-button>
  <va-button disabled>Disabled</va-button>
  
  <!-- Rounded -->
  <va-button round>Rounded</va-button>
  
  <!-- Outlined -->
  <va-button border-color="primary">Outlined</va-button>
  
  <!-- Gradient -->
  <va-button gradient>Gradient</va-button>
</template>
```

**Key Props:**

| Prop | Type | Default | Description |
|------|------|---------|-------------|
| `color` | String | `'primary'` | Button color |
| `size` | String | `'medium'` | `'small'` / `'medium'` / `'large'` |
| `preset` | String | - | Style preset |
| `icon` | String | - | Left icon name |
| `icon-right` | String | - | Right icon name |
| `loading` | Boolean | `false` | Show loading state |
| `disabled` | Boolean | `false` | Disable button |
| `round` | Boolean | `false` | Rounded corners |
| `gradient` | Boolean | `false` | Gradient background |
| `border-color` | String | - | Outline border color |

---

### Input (`va-input`)

```vue
<template>
  <!-- Basic -->
  <va-input v-model="value" label="Username" placeholder="Enter username" />
  
  <!-- Styles -->
  <va-input v-model="value" /> <!-- Default (outlined) -->
  <va-input v-model="value" preset="solid" />
  <va-input v-model="value" preset="bordered" />
  
  <!-- With Validation -->
  <va-input 
    v-model="email" 
    label="Email"
    :rules="[(v) => /.+@.+\..+/.test(v) || 'Invalid email']"
  />
  
  <!-- Counter -->
  <va-input v-model="text" label="Bio" counter :maxlength="100" />
  
  <!-- Messages -->
  <va-input v-model="value" :messages="['Hint message']" />
  <va-input v-model="value" error :error-messages="['Error message']" />
  <va-input v-model="value" success :messages="['Success!']" />
  
  <!-- Textarea -->
  <va-input v-model="text" type="textarea" label="Description" />
  
  <!-- With Slots -->
  <va-input v-model="search">
    <template #prependInner>
      <va-icon name="search" />
    </template>
    <template #appendInner>
      <va-icon name="clear" @click="search = ''" />
    </template>
  </va-input>
</template>
```

**Key Props:**

| Prop | Type | Default | Description |
|------|------|---------|-------------|
| `v-model` | String | - | Input value |
| `label` | String | - | Label text |
| `placeholder` | String | - | Placeholder text |
| `type` | String | `'text'` | Input type |
| `preset` | String | - | `'solid'` / `'bordered'` |
| `rules` | Array | - | Validation rules |
| `messages` | Array | - | Hint messages |
| `error` | Boolean | `false` | Error state |
| `error-messages` | Array | - | Error messages |
| `success` | Boolean | `false` | Success state |
| `counter` | Boolean | `false` | Show character counter |
| `maxlength` | Number | - | Maximum characters |
| `disabled` | Boolean | `false` | Disable input |
| `readonly` | Boolean | `false` | Read-only state |

**Slots:**

| Slot | Description |
|------|-------------|
| `prepend` | Content before input (outer) |
| `prependInner` | Content before input (inner) |
| `append` | Content after input (outer) |
| `appendInner` | Content after input (inner) |

---

### Date Picker (`va-date-picker`)

```vue
<template>
  <!-- Basic -->
  <va-date-picker v-model="date" />
  
  <!-- Mode: Single (default) -->
  <va-date-picker v-model="singleDate" mode="single" />
  
  <!-- Mode: Multiple -->
  <va-date-picker v-model="multipleDates" mode="multiple" />
  
  <!-- Mode: Range -->
  <va-date-picker v-model="dateRange" mode="range" />
  
  <!-- First Day of Week -->
  <va-date-picker v-model="date" first-weekday="Monday" />
  
  <!-- Highlight Weekends -->
  <va-date-picker v-model="date" highlight-weekends />
  
  <!-- Show Other Month Days -->
  <va-date-picker v-model="date" show-other-months />
  
  <!-- Disable Specific Dates -->
  <va-date-picker 
    v-model="date" 
    :allowed-days="(date) => date.getDay() !== 0"
  />
  
  <!-- Pick Month/Year Only -->
  <va-date-picker v-model="month" type="month" />
  <va-date-picker v-model="year" type="year" />
  
  <!-- View Configuration -->
  <va-date-picker 
    v-model="date" 
    :view="{ type: 'day', year: 2024, month: 0 }"
  />
  
  <!-- Customize Month/Weekday Names -->
  <va-date-picker 
    v-model="date"
    :month-names="['一月', '二月', '三月', ...]"
    :weekday-names="['日', '一', '二', '三', '四', '五', '六']"
  />
  
  <!-- Colors -->
  <va-date-picker v-model="date" color="success" />
  
  <!-- States -->
  <va-date-picker v-model="date" readonly />
  <va-date-picker v-model="date" disabled />
</template>

<script setup>
import { ref } from 'vue';

const date = ref(new Date());
const singleDate = ref(null);
const multipleDates = ref([]);
const dateRange = ref({ start: null, end: null });
const month = ref(new Date());
const year = ref(new Date());
</script>
```

**Key Props:**

| Prop | Type | Default | Description |
|------|------|---------|-------------|
| `v-model` | Date / Date[] / Object | - | Selected value |
| `mode` | String | `'auto'` | `'single'` / `'multiple'` / `'range'` |
| `type` | String | `'day'` | `'day'` / `'month'` / `'year'` |
| `color` | String | - | Theme color |
| `first-weekday` | String | `'Sunday'` | `'Sunday'` / `'Monday'` |
| `highlight-weekends` | Boolean | `false` | Highlight weekend cells |
| `highlight-today` | Boolean | `true` | Highlight today |
| `show-other-months` | Boolean | `false` | Show adjacent month days |
| `allowed-days` | Function | - | `(date) => boolean` |
| `allowed-months` | Function | - | `(date) => boolean` |
| `allowed-years` | Function | - | `(date) => boolean` |
| `month-names` | Array | English | 12 month names |
| `weekday-names` | Array | English | 7 weekday abbreviations |
| `start-year` | Number | `1970` | Earliest selectable year |
| `end-year` | Number | `2075` | Latest selectable year |
| `disabled` | Boolean | `false` | Disable picker |
| `readonly` | Boolean | `false` | Read-only state |
| `stateful` | Boolean | `false` | Allow undefined initial value |

**Model Value Formats:**

| Mode | Type | Example |
|------|------|---------|
| `single` | `Date` | `new Date()` |
| `multiple` | `Date[]` | `[new Date(), new Date()]` |
| `range` | `Object` | `{ start: Date, end: Date }` |

---

## Common Components Reference

| Component | Description |
|-----------|-------------|
| `va-button` | Standard button with variants |
| `va-input` | Text input with validation |
| `va-select` | Dropdown selection |
| `va-checkbox` | Checkbox input |
| `va-radio` | Radio button |
| `va-switch` | Toggle switch |
| `va-date-picker` | Calendar date picker |
| `va-date-input` | Date input with picker dropdown |
| `va-modal` | Modal dialog |
| `va-card` | Card container |
| `va-tabs` | Tab navigation |
| `va-table` | Data table |
| `va-pagination` | Page navigation |
| `va-navbar` | Navigation bar |
| `va-sidebar` | Side navigation |
| `va-alert` | Alert messages |
| `va-toast` | Toast notifications |
| `va-progress-bar` | Progress indicator |
| `va-avatar` | User avatar |
| `va-badge` | Badge/chip |
| `va-icon` | Material icon |

---

## Global Configuration

```javascript
import { createVuestic } from 'vuestic-ui';

createVuestic({
  config: {
    colors: {
      presets: {
        light: { primary: '#154EC1' },
        dark: { primary: '#4B8BFF' }
      }
    },
    components: {
      VaButton: {
        color: 'primary',
        size: 'medium'
      },
      VaInput: {
        color: 'primary'
      }
    }
  }
});
```

---

## Composables

### useColors

```javascript
import { useColors } from 'vuestic-ui';

const { 
  colors,           // Current color palette
  getColor,         // Get color value by name
  setColor,         // Set color value
  applyPreset,      // Apply theme preset
  currentPresetName // Current preset name
} = useColors();

// Examples
const primary = getColor('primary');
setColor('primary', '#ff0000');
applyPreset('dark');
```

### useModal

```javascript
import { useModal } from 'vuestic-ui';

const { init, confirm } = useModal();

// Confirmation dialog
const result = await confirm({
  message: 'Are you sure?',
  okText: 'Yes',
  cancelText: 'No'
});
```

### useToast

```javascript
import { useToast } from 'vuestic-ui';

const { init, notify, close, closeAll } = useToast();

notify({
  message: 'Operation successful!',
  color: 'success',
  position: 'bottom-right'
});
```

---

## CSS Variables Reference

Use in custom components to match Vuestic theme:

```css
.custom-component {
  /* Colors */
  color: var(--va-primary);
  background: var(--va-background-primary);
  border-color: var(--va-background-border);
  
  /* Text */
  color: var(--va-text-primary);
  
  /* Spacing (if defined) */
  padding: var(--va-spacing);
  
  /* Shadows */
  box-shadow: var(--va-shadow);
}
```

---

## Quick Checklist

- [ ] `npm install vuestic-ui` installed
- [ ] Fonts added (Source Sans Pro, Material Icons)
- [ ] `createVuestic()` configured in main.js
- [ ] `import "vuestic-ui/css"` imported
- [ ] Components using theme colors
- [ ] Form validation rules defined
- [ ] Theme switching implemented (if needed)

## Resources

- **Documentation**: https://ui.vuestic.dev/
- **Installation**: https://ui.vuestic.dev/getting-started/installation
- **Colors**: https://ui.vuestic.dev/styles/colors
- **Components**: https://ui.vuestic.dev/ui-elements/button
- **GitHub**: https://github.com/epicmaxco/vuestic-ui
