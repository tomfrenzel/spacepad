<?php

use App\Models\Device;
use App\Models\Display;
use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;

uses(RefreshDatabase::class);

beforeEach(function () {
    $this->user = User::factory()->active()->unlimited()->create();
    $this->workspace = $this->user->primaryWorkspace();
    session()->put('selected_workspace_id', $this->workspace->id);
    $this->display = Display::factory()->create([
        'user_id' => $this->user->id,
        'workspace_id' => $this->workspace->id,
        'status' => 'active',
    ]);
});

test('the display password is write-only, encrypted, and can be reset to the panel default', function () {
    $url = route('displays.qbic-led.update', $this->display);
    $this->actingAs($this->user)->put($url, ['password' => 'test override'])->assertRedirect();
    $this->display->refresh();
    expect($this->display->qbic_led_password)->toBe('test override')
        ->and($this->display->getRawOriginal('qbic_led_password'))->not->toContain('test override')
        ->and($this->display->toArray())->not->toHaveKey('qbic_led_password');

    $this->get(route('displays.configure', $this->display))->assertOk()->assertDontSee('test override');
    $this->put($url, ['password' => ''])->assertRedirect();
    expect($this->display->fresh()->qbic_led_password)->toBeNull();
});

test('another workspace cannot change the panel password', function () {
    $other = User::factory()->active()->unlimited()->create();
    $this->actingAs($other)->put(route('displays.qbic-led.update', $this->display), [
        'password' => 'other value',
    ])->assertForbidden();
    expect($this->display->fresh()->qbic_led_password)->toBeNull();
});

test('only the assigned device requesting Qbic settings receives the password', function () {
    $this->display->qbic_led_password = 'test override';
    $this->display->save();
    $device = Device::factory()->create([
        'user_id' => $this->user->id,
        'workspace_id' => $this->workspace->id,
        'display_id' => $this->display->id,
    ]);
    $url = "/api/displays/{$this->display->id}/data";
    $this->actingAs($device)->getJson('/api/displays')->assertOk()->assertDontSee('test override');
    $this->getJson($url)->assertOk()->assertJsonMissingPath('data.qbic_led_password');
    $this->getJson($url.'?led_driver=qbic')->assertOk()
        ->assertJsonPath('data.qbic_led_password', 'test override');
    $device->update(['display_id' => null]);
    $this->getJson($url.'?led_driver=qbic')->assertOk()->assertJsonMissingPath('data.qbic_led_password');
});
