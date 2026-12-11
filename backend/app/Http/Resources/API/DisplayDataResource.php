<?php

namespace App\Http\Resources\API;

use App\Models\Device;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\JsonResource;

class DisplayDataResource extends JsonResource
{
    /**
     * Transform the resource into an array.
     *
     * @param  Request  $request
     */
    public function toArray($request): array
    {
        $device = $request->user();
        $display = $this['display'];

        return [
            'display' => DisplayResource::make($display),
            'events' => EventResource::collection($this['events']),
            'qbic_led_password' => $this->when(
                $request->query('led_driver') === 'qbic' && $device instanceof Device && $device->display_id === $display->id,
                fn () => $display->qbic_led_password,
            ),
        ];
    }
}
